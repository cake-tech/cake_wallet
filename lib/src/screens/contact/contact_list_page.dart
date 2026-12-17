import "dart:async";

import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/entities/contact_base.dart';
import 'package:cake_wallet/entities/contact_record.dart';
import 'package:cake_wallet/entities/wallet_contact.dart';
import 'package:cake_wallet/entities/wallet_list_order_types.dart';
import 'package:cake_wallet/generated/i18n.dart';
import "package:cake_wallet/new-ui/page_open_listener.dart";
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/screens/dashboard/widgets/filter_list_widget.dart';
import 'package:cake_wallet/src/screens/wallet_list/filtered_list.dart';
import 'package:cake_wallet/src/widgets/alert_with_two_actions.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/src/widgets/gradient_background.dart';
import 'package:cake_wallet/src/widgets/standard_list.dart';
import 'package:cake_wallet/utils/address_formatter.dart';
import 'package:cake_wallet/utils/feature_flag.dart';
import 'package:cake_wallet/utils/show_bar.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/contact_list/contact_list_view_model.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import "package:cw_core/evm_network.dart";
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

class ContactListPage extends BasePage implements PageOpenListener {
  ContactListPage(this.contactListViewModel, this.authService, {this.showAddButton = false});

  final ContactListViewModel contactListViewModel;
  final AuthService authService;
  final bool showAddButton;

  @override
  bool get gradientBackground => true;

  @override
  String get title => S.current.address_book;

  @override
  Widget? trailing(BuildContext context) {
    if (!showAddButton) return SizedBox.shrink();
    return MergeSemantics(
      child: Container(
        width: 36.0,
        height: 36.0,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).colorScheme.surfaceContainer,
        ),
        child: Semantics(
          identifier: "contact_list_page_add_contact_button_key",
          label: S.of(context).add_contact,
          button: true,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Icon(
                Icons.add,
                color: Theme.of(context).colorScheme.primary,
                size: 22.0,
              ),
              ButtonTheme(
                minWidth: 32.0,
                height: 32.0,
                child: TextButton(
                  key: ValueKey("contact_list_page_add_contact_button_key"),
                  // FIX-ME: Style
                  //shape: CircleBorder(),
                  onPressed: () async {
                    if (contactListViewModel.shouldRequireTOTP2FAForAddingContacts) {
                      authService.authenticateAction(
                        context,
                        route: Routes.addressBookAddContact,
                        conditionToDetermineIfToUse2FA:
                            contactListViewModel.shouldRequireTOTP2FAForAddingContacts,
                      );
                    } else {
                      await Navigator.of(context).pushNamed(Routes.addressBookAddContact);
                    }
                  },
                  child: Offstage(),
                ),
              )
            ],
          ),
        ),
      ),
    );
  }

  @override
  void onPageOpen() {
    unawaited(contactListViewModel.loadWalletContacts());
  }

  @override
  Widget body(BuildContext context) => ContactPageBody(contactListViewModel: contactListViewModel);
}

class ContactPageBody extends StatefulWidget {
  const ContactPageBody({required this.contactListViewModel});

  final ContactListViewModel contactListViewModel;

  @override
  State<ContactPageBody> createState() => _ContactPageBodyState();
}

class _ContactPageBodyState extends State<ContactPageBody> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late ContactListViewModel contactListViewModel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    contactListViewModel = widget.contactListViewModel;
  }

  @override
  void dispose() {
    _tabController.dispose();
    contactListViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GradientBackground(
      scaffold: Padding(
        padding: const EdgeInsets.only(),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 24, right: 24, bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TabBar(
                  controller: _tabController,
                  splashFactory: NoSplash.splashFactory,
                  indicatorSize: TabBarIndicatorSize.label,
                  isScrollable: true,
                  labelStyle: Theme.of(context).textTheme.bodyLarge!.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                  unselectedLabelStyle: Theme.of(context).textTheme.bodyLarge!.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                  indicatorColor: Theme.of(context).colorScheme.primary,
                  indicatorPadding: EdgeInsets.zero,
                  labelPadding: EdgeInsets.only(right: 24),
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  padding: EdgeInsets.zero,
                  tabs: [
                    Tab(text: S.of(context).wallets),
                    Tab(text: S.of(context).contact_list_contacts),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  Observer(
                    builder: (final BuildContext context) => _buildWalletContacts(context),
                  ),
                  ContactListBody(
                    contactListViewModel: widget.contactListViewModel,
                    tabController: _tabController,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWalletContacts(BuildContext context) {
    final walletContacts = widget.contactListViewModel.walletContactsToShow;

    final groupedContacts = <String, List<ContactBase>>{};
    for (var contact in walletContacts) {
      final baseName = _extractBaseName(contact.name);
      groupedContacts.putIfAbsent(baseName, () => []).add(contact);
    }

    return ListView.builder(
      padding: EdgeInsets.only(bottom: 128),
      itemCount: groupedContacts.length * 2,
      itemBuilder: (context, index) {
        if (index.isOdd) {
          return StandardListSeparator(height: 0);
        } else {
          final groupIndex = index ~/ 2;
          final groupName = groupedContacts.keys.elementAt(groupIndex);
          final groupContacts = groupedContacts[groupName]!;

          if (groupContacts.length == 1) {
            final contact = groupContacts[0];
            return generateRaw(context, contact);
          } else {
            final activeContact = groupContacts.firstWhere(
              (contact) => contact is WalletContact && contact.isActive,
              orElse: () => groupContacts[0],
            );

            return Padding(
              padding: const EdgeInsets.only(left: 16, right: 16, top: 4, bottom: 4),
              child: ExpansionTile(
                title: Text(
                  groupName,
                  style: Theme.of(context).textTheme.bodyMedium!,
                ),
                leading: _buildCurrencyIcon(activeContact),
                tilePadding: const EdgeInsets.only(left: 16, right: 16),
                childrenPadding: const EdgeInsets.only(left: 16),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                expandedAlignment: Alignment.topLeft,
                backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
                collapsedBackgroundColor: Theme.of(context).colorScheme.surfaceContainer,
                collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                children: groupContacts.map((contact) => generateRaw(context, contact)).toList(),
              ),
            );
          }
        }
      },
    );
  }

  String _extractBaseName(String name) {
    final bracketIndex = name.indexOf('(');
    return (bracketIndex != -1) ? name.substring(0, bracketIndex).trim() : name;
  }

  Widget generateRaw(BuildContext context, ContactBase contact) {
    final currencyIcon = _buildCurrencyIcon(contact);

    return GestureDetector(
      onTap: () async {
        if (!widget.contactListViewModel.isEditable) {
          Navigator.of(context).pop(contact);
          return;
        }

        final isCopied = await DialogService.showNameAndAddressDialog(context, contact);

        if (isCopied) {
          await Clipboard.setData(ClipboardData(text: contact.address));
          await showBar<void>(context, S.of(context).copied_to_clipboard);
        }
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(18)),
          color: Theme.of(context).colorScheme.surfaceContainer,
        ),
        margin: const EdgeInsets.only(top: 4, bottom: 4, left: 16, right: 16),
        padding: const EdgeInsets.only(top: 16, bottom: 16, right: 16, left: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.start,
          children: <Widget>[
            currencyIcon,
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: 12),
                child: Text(
                  contact.name,
                  style: Theme.of(context).textTheme.bodyMedium!,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrencyIcon(ContactBase contact) {
    final addedNetwork = AddedNetworkCurrency.of(contact.type);
    final image = (contact is WalletContact && contact.walletType != null)
        ? getCryptoCurrencyIconForWalletListItem(contact.walletType!, chainId: contact.chainId)
        : contact.type.iconPath;
    return (addedNetwork != null || (image != null && image.isNotEmpty))
        ? CakeImageWidget(
            imageUrl: image,
            height: 24,
            width: 24,
            isRoundedSquare: addedNetwork != null,
            isOutlined: addedNetwork != null,
            fallbackName: addedNetwork?.networkName,
          )
        : const SizedBox(height: 24, width: 24);
  }
}

class ContactListBody extends StatefulWidget {
  ContactListBody({required this.contactListViewModel, required this.tabController});

  final ContactListViewModel contactListViewModel;
  final TabController tabController;

  @override
  State<ContactListBody> createState() => _ContactListBodyState();
}

class _ContactListBodyState extends State<ContactListBody> {
  bool _isContactsTabActive = false;

  @override
  void initState() {
    super.initState();
    widget.tabController.addListener(_handleTabChange);
  }

  void _handleTabChange() {
    setState(() {
      _isContactsTabActive = widget.tabController.index == 1;
    });
  }

  @override
  void dispose() {
    widget.tabController.removeListener(_handleTabChange);
    if (widget.contactListViewModel.settingsStore.contactListOrder == FilterListOrderType.Custom) {
      widget.contactListViewModel.saveCustomOrder();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contacts = widget.contactListViewModel.isEditable
        ? widget.contactListViewModel.contacts
        : widget.contactListViewModel.contactsToShow;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        child: FilteredList(
          list: contacts,
          updateFunction: widget.contactListViewModel.reorderAccordingToContactList,
          canReorder: widget.contactListViewModel.isEditable,
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 250),
          itemBuilder: (context, index) {
            final contact = contacts[index];
            final contactContent =
                generateContactRaw(context, contact, contacts.length == index + 1);
            return GestureDetector(
              key: Key('${contact.name}'),
              onTap: () async {
                if (!widget.contactListViewModel.isEditable) {
                  Navigator.of(context).pop(contact);
                  return;
                }

                final isCopied = await DialogService.showNameAndAddressDialog(context, contact);

                if (isCopied) {
                  await Clipboard.setData(ClipboardData(text: contact.address));
                  await showBar<void>(context, S.of(context).copied_to_clipboard);
                }
              },
              behavior: HitTestBehavior.opaque,
              child: widget.contactListViewModel.isEditable
                  ? Slidable(
                      key: Key('${contact.key}'),
                      endActionPane: _actionPane(context, contact),
                      child: contactContent,
                    )
                  : contactContent,
            );
          },
        ),
      ),
      floatingActionButton: _isContactsTabActive && widget.contactListViewModel.isEditable
          ? filterButtonWidget(context, widget.contactListViewModel)
          : null,
    );
  }

  Widget generateContactRaw(BuildContext context, ContactRecord contact, bool isLast) {
    const l2NativeChainIcons = {
      CryptoCurrency.baseEth: "assets/new-ui/crypto_full_icons/base.svg",
      CryptoCurrency.arbEth: "assets/new-ui/crypto_full_icons/arbitrum.svg",
      CryptoCurrency.robEth: "assets/new-ui/crypto_full_icons/robinhood.svg",
    };
    final addedNetwork = AddedNetworkCurrency.of(contact.type);
    final image = addedNetwork != null
        ? addedNetwork.chainIconPath
        : l2NativeChainIcons[contact.type] ?? contact.type.iconPath;
    final currencyIcon = (addedNetwork != null || (image != null && image.isNotEmpty))
        ? CakeImageWidget(
            imageUrl: image,
            height: 24,
            width: 24,
            isRoundedSquare: addedNetwork != null,
            isOutlined: addedNetwork != null,
            fallbackName: addedNetwork?.networkName,
          )
        : const SizedBox(height: 24, width: 24);

    return Column(
      children: [
        Container(
          key: Key('${contact.name}'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(18)),
            color: Theme.of(context).colorScheme.surfaceContainer,
          ),
          margin: const EdgeInsets.only(top: 4, bottom: 4, left: 16, right: 16),
          padding: const EdgeInsets.only(top: 16, bottom: 16, right: 16, left: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.start,
            children: <Widget>[
              currencyIcon,
              Expanded(
                  child: Padding(
                padding: EdgeInsets.only(left: 12),
                child: Text(
                  contact.name,
                  style: Theme.of(context).textTheme.bodyMedium!,
                ),
              ))
            ],
          ),
        ),
      ],
    );
  }

  ActionPane _actionPane(BuildContext context, ContactRecord contact) {
    return ActionPane(
      motion: const ScrollMotion(),
      extentRatio: 0.4,
      children: [
        SlidableAction(
          onPressed: (_) async => await Navigator.of(context)
              .pushNamed(Routes.addressBookAddContact, arguments: contact),
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          icon: Icons.edit,
          label: S.of(context).edit,
        ),
        SlidableAction(
          onPressed: (_) async {
            final isDelete = await DialogService.showAlertDialog(context);

            if (isDelete) {
              await widget.contactListViewModel.delete(contact);
            }
          },
          backgroundColor: Theme.of(context).colorScheme.error,
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          icon: CupertinoIcons.delete,
          label: S.of(context).delete,
        ),
      ],
    );
  }

  Widget filterButtonWidget(BuildContext context, ContactListViewModel contactListViewModel) {
    final filterIcon = Image.asset(
      'assets/images/filter_icon.png',
      color: Theme.of(context).colorScheme.onSurface,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 48),
      child: MergeSemantics(
        child: SizedBox(
          height: 58,
          width: 58,
          child: ButtonTheme(
            minWidth: double.minPositive,
            child: Semantics(
              container: true,
              child: GestureDetector(
                onTap: () async {
                  await showPopUp<void>(
                    context: context,
                    builder: (context) => FilterListWidget(
                      initalType: contactListViewModel.orderType,
                      initalAscending: contactListViewModel.ascending,
                      onClose: (bool ascending, FilterListOrderType type) async {
                        contactListViewModel.setAscending(ascending);
                        await contactListViewModel.setOrderType(type);
                      },
                    ),
                  );
                },
                child: Semantics(
                  label: 'Transaction Filter',
                  button: true,
                  enabled: true,
                  child: Container(
                    height: 36,
                    width: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Theme.of(context).colorScheme.surfaceContainer,
                    ),
                    child: filterIcon,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DialogService {
  static Future<bool> showAlertDialog(BuildContext context) async {
    return await showPopUp<bool>(
            context: context,
            builder: (BuildContext context) {
              return AlertWithTwoActions(
                  alertTitle: S.of(context).address_remove_contact,
                  alertContent: S.of(context).address_remove_content,
                  rightButtonText: S.of(context).remove,
                  leftButtonText: S.of(context).cancel,
                  actionRightButton: () => Navigator.of(context).pop(true),
                  actionLeftButton: () => Navigator.of(context).pop(false));
            }) ??
        false;
  }

  static Future<bool> showNameAndAddressDialog(BuildContext context, ContactBase contact) async {
    return await showPopUp<bool>(
            context: context,
            builder: (BuildContext context) {
              return AlertWithTwoActions(
                  alertTitle: contact.name,
                  alertContent: contact.address,
                  alertContentTextWidget: AddressFormatter.buildSegmentedAddress(
                    address: contact.address,
                    textAlign: TextAlign.center,
                    walletType: cryptoCurrencyOrTokenToWalletType(contact.type),
                    evenTextStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(
                          fontSize: 16,
                          decoration: TextDecoration.none,
                        ),
                  ),
                  rightButtonText: S.of(context).copy,
                  leftButtonText: S.of(context).cancel,
                  actionRightButton: () => Navigator.of(context).pop(true),
                  actionLeftButton: () => Navigator.of(context).pop(false));
            }) ??
        false;
  }
}
