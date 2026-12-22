import 'dart:ui';

import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/long_press_menu/long_press_popup.dart';
import 'package:cake_wallet/new-ui/widgets/addresses_page/address_info.dart';
import 'package:cake_wallet/new-ui/widgets/addresses_page/address_label_input.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/cards/balance_card.dart';
import 'package:cake_wallet/new-ui/widgets/long_press_menu/long_press_menu.dart';
import 'package:cake_wallet/new-ui/widgets/money/money_text.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/utils/address_formatter.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/dashboard/dashboard_view_model.dart';
import 'package:cake_wallet/view_model/wallet_address_list/wallet_address_list_item.dart';
import 'package:cake_wallet/view_model/wallet_address_list/wallet_address_list_view_model.dart';
import 'package:cw_core/card_design.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

import 'package:cake_wallet/utils/list_item.dart';
import 'package:mobx/mobx.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';


class AddressesPageArgs {
  AddressesPageArgs({required this.showHidden, this.popOnSelection = false});

  final bool showHidden;
  final bool popOnSelection;
}


class NewAddressesPage extends StatefulWidget {
  const NewAddressesPage(
      {super.key,
      required this.addressListViewModel,
      required this.dashboardViewModel,
      required this.showHidden, required this.popOnSelection});

  final WalletAddressListViewModel addressListViewModel;
  final DashboardViewModel dashboardViewModel;
  final bool showHidden;
  final bool popOnSelection;

  @override
  State<NewAddressesPage> createState() => _NewAddressesPageState();
}

class _NewAddressesPageState extends State<NewAddressesPage> {
  List<ListItem> getItems(List<ListItem> list) {
    return list.where((element) {
      if (element is WalletAddressListItem) {
        if (!element.isHidden && !widget.showHidden) return true;
        if (element.isHidden && widget.showHidden) return true;
        return false;
      }
      return false;
    }).toList();
  }

  List<ListItem> items = [];

  late final TextEditingController _searchController;

  CardDesign? design;
  ReactionDisposer? _cardDesignsDisposer;

  void updateItems() {
    setState(() {
      items = getItems(widget.addressListViewModel.forceRecomputeItems);
    });
  }

  @override
  void initState() {
    super.initState();

    items = getItems(widget.addressListViewModel.items);
    _searchController = TextEditingController()
      ..addListener(() {
        setState(() {});
      });

    loadCardDesign();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _cardDesignsDisposer = reaction((_) => widget.dashboardViewModel.currentCardDesign, (value) {
        if (!mounted) return;
        setState(() {
          design = widget.dashboardViewModel.currentCardDesign;
        });
      });
    });
  }

  Future<void> loadCardDesign() async {
    await widget.dashboardViewModel.loadCardDesigns();
    if (!mounted) return;
    setState(() {
      design = widget.dashboardViewModel.currentCardDesign;
    });
  }

  @override
  void dispose() {
    _cardDesignsDisposer?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filteredItems = items.where((item) {
      if (item is! WalletAddressListItem) return false;
      if (query.isEmpty) return true;
      return item.address.toLowerCase().contains(query) ||
          (item.name ?? '').toLowerCase().contains(query);
    }).toList();

    return Container(
      decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      child: Column(
        spacing: 12.0,
        children: [
          ModalTopBar(
              testId: "addresses_page_top_bar",
              title: widget.showHidden ? S.of(context).hidden_addresses : S.of(context).addresses,
              leadingIcon: Icon(Icons.arrow_back),
              leadingSemanticLabel: S.of(context).seed_alert_back,
              onLeadingPressed: Navigator.of(context).pop,
              onTrailingPressed: () {}),
          Expanded(
            child: Stack(
              children: [
                SafeArea(
                  top: false,
                  bottom: false,
                  child: CustomScrollView(
                    controller: ModalScrollController.of(context),
                    slivers: [
                      if (!widget.showHidden)
                        SliverToBoxAdapter(
                          child: Column(
                            spacing: 16,
                            children: [
                              if (widget.dashboardViewModel.isMultiAccountsEnabled)
                                FractionallySizedBox(
                                  widthFactor: 0.9,
                                  child: Observer(
                                    builder: (_) => AccountPreviewHeader(
                                      dashboardViewModel: widget.dashboardViewModel,
                                      design: design,
                                    ),
                                  ),
                                ),
                              Text(
                                S.of(context).long_press_edit_address,
                                style: TextStyle(
                                    fontSize: 10,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                              if(!widget.popOnSelection)
                              ShowHiddenButton()
                            ],
                          ),
                        ),
                      SliverPadding(
                        padding: EdgeInsets.only(bottom: 64),
                        sliver: SliverList.separated(
                          itemCount: filteredItems.length,
                          itemBuilder: (context, index) {
                            final item = filteredItems[index];
                            if (item is WalletAddressListItem) {
                              return Observer(
                                builder: (_) => AddressRow(
                                  selected:
                                      item.address == widget.addressListViewModel.address.address,
                                  first: (widget.showHidden || widget.popOnSelection) && index == 0,
                                  last: index == filteredItems.length - 1,
                                  item: item,
                                  onSelect: () {
                                    if(widget.popOnSelection) {
                                      Navigator.of(context).pop(item.address);
                                    } else {
                                      widget.addressListViewModel.setAddress(item);
                                    }
                                  },
                                  onLabelChanged: updateItems,
                                  onAddressHidden: () async {
                                    await widget.addressListViewModel.toggleHideAddress(item);
                                    updateItems();
                                  },
                                  walletType: widget.addressListViewModel.type,
                                  hasBalance: widget.addressListViewModel.isBalanceAvailable,
                                  hasReceived: widget.addressListViewModel.isReceivedAvailable,
                                ),
                              );
                            }
                            return SizedBox.shrink();
                          },
                          separatorBuilder: (_, __) => Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: Container(
                              height: 1,
                              color: Theme.of(context).colorScheme.surfaceContainerHigh,
                            ),
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(child: SizedBox(height: 72))
                    ],
                  ),
                ),
                SafeArea(
                  child: Padding(
                      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
                      child: AddressSearchBox(controller: _searchController)),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }
}

class AddressSearchBox extends StatelessWidget {
  const AddressSearchBox({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30.0, vertical: 18.0),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh.withAlpha(128),
                  border: Border.all(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest, width: 1),
                  borderRadius: BorderRadius.circular(99999)),
              // The hint names the field only while it is empty, so the label is
              // supplied once there is text to keep exactly one announcement.
              child: MergeSemantics(
                child: Semantics(
                  label: controller.text.isEmpty ? null : S.of(context).search,
                  child: TextField(
                    controller: controller,
                    decoration: InputDecoration(
                      hintText: S.of(context).search,
                      hintStyle: TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
                      prefixIcon: ExcludeSemantics(child: Icon(Icons.search)),
                      filled: false,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(99999),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(99999),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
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

class AccountPreviewHeader extends StatelessWidget {
  AccountPreviewHeader({super.key, required this.dashboardViewModel, required this.design});

  final DashboardViewModel dashboardViewModel;
  final CardDesign? design;

  @override
  Widget build(BuildContext context) => Container(
      height: 64,
      decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: EdgeInsets.all(12.0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              spacing: 10,
              children: [
                Observer(
                  builder: (_) => BalanceCard(
                      asset: dashboardViewModel.wallet.currency,
                      borderRadius: 5, width: 50, design: design ?? CardDesign.genericDefault),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      dashboardViewModel.accountListViewModel?.selectedAccount?.label ?? '',
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary),
                    ),
                    Text(
                      dashboardViewModel.wallet.name,
                      style: TextStyle(
                          fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    )
                  ],
                ),
              ],
            ),
            Row(
              spacing: 12,
              children: [
                Container(
                  width: 1,
                  height: 40,
                  decoration:
                      BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHigh),
                ),
                Text(dashboardViewModel.balanceViewModel.balances.values.first.availableBalance)
              ],
            )
          ],
        ),
      ),
    );
}

class AddressRow extends StatelessWidget {
  const AddressRow({
    super.key,
    required this.selected,
    required this.first,
    required this.last,
    required this.item,
    required this.onSelect,
    required this.walletType,
    required this.onLabelChanged,
    required this.onAddressHidden,
    required this.hasBalance,
    required this.hasReceived,
  });

  final bool selected;
  final bool first;
  final bool last;
  final WalletAddressListItem item;
  final VoidCallback onSelect;
  final VoidCallback onLabelChanged;
  final VoidCallback onAddressHidden;
  final WalletType walletType;
  final bool hasBalance;
  final bool hasReceived;

  @override
  Widget build(BuildContext context) {
    final hasLabel = item.name != null && item.name!.isNotEmpty;
    final hideLabel = item.isHidden ? S.of(context).unhide_address : S.of(context).hide_address;

    Future<void> editLabel() async {
      final res = await showPopUp(
          context: context, builder: (context) => getIt.get<AddressLabelInputPopup>(param1: item));

      if (res != null) {
        onLabelChanged();
      }
    }

    Future<void> showInfo() async {
      await showPopUp(
          context: context, builder: (context) => getIt.get<AddressInfoPopup>(param1: item));
    }

    // The row is a single control: selection on tap, and the actions that are
    // otherwise reachable only by long press exposed as custom actions.
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
          CustomSemanticsAction(label: S.of(context).set_label): editLabel,
          CustomSemanticsAction(label: hideLabel): onAddressHidden,
          CustomSemanticsAction(label: S.of(context).info): showInfo,
        },
        child: GestureDetector(
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: LongPressPopupBuilder(
              popup: LongPressMenu(
                items: [
                  LongPressMenuItem(
                      label: S.of(context).set_label,
                      iconPath: "assets/new-ui/address_set_label.svg",
                      onSelected: () {
                        Navigator.of(context, rootNavigator: true).pop();
                        editLabel();
                      }),
                  LongPressMenuItem(
                      label: hideLabel,
                      iconPath: "assets/new-ui/address_hide.svg",
                      onSelected: () {
                        Navigator.of(context, rootNavigator: true).pop();
                        onAddressHidden();
                      },
                      color: Theme.of(context).colorScheme.error),
                  LongPressMenuItem(
                      label: S.of(context).info,
                      iconPath: "assets/images/info_icon.svg",
                      onSelected: () {
                        Navigator.of(context, rootNavigator: true).pop();
                        showInfo();
                      }),
                ],
              ),
              child: AnimatedContainer(
                duration: Duration(milliseconds: 150),
                decoration: BoxDecoration(
                  color: selected
                      ? Theme.of(context).colorScheme.surfaceContainerHighest
                      : Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(first ? 16 : 0),
                    bottom: Radius.circular(last ? 16 : 0),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Row(
                    spacing: 8,
                    mainAxisSize: MainAxisSize.max,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Row(
                              spacing: 4,
                              children: [
                                if (hasLabel)
                                  Text(
                                    item.name!,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context).colorScheme.onSurface,
                                        fontWeight: FontWeight.w500),
                                  ),
                                Expanded(
                                  child: AddressFormatter.buildSegmentedAddress(
                                      address: item.address,
                                      walletType: walletType,
                                      textAlign: TextAlign.left,
                                      evenTextStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w400,
                                            color: hasLabel
                                                ? Theme.of(context).colorScheme.onSurfaceVariant
                                                : Theme.of(context).colorScheme.onSurface,
                                          ),
                                      shouldTruncate: (hasLabel)),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "${S.of(context).transactions}: ${item.txCount}",
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      "${hasReceived ? S.of(context).received : S.of(context).balance}: ",
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    MoneyText.optional(
                                      item.balance,
                                      fractionalDigits: item.balance?.decimals ?? 8,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          ],
                        ),
                      ),
                      // The row's selected state carries this information.
                      if (selected)
                        ExcludeSemantics(
                            child: CakeImageWidget(imageUrl: "assets/new-ui/checkmark.svg"))
                    ],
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

class ShowHiddenButton extends StatelessWidget {
  const ShowHiddenButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(
        children: [
          Material(
            child: MergeSemantics(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: () {
                    Navigator.of(context).pushNamed(Routes.receiveAddresses, arguments: true);
                  },
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(S.of(context).show_hidden_addresses),
                          ExcludeSemantics(
                            child: RotatedBox(
                                quarterTurns: 1,
                                child:
                                    CakeImageWidget(imageUrl: "assets/new-ui/dropdown_arrow.svg")),
                          )
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            height: 1,
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
          ),
        ],
      ),
    );
  }
}
