import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/contact_base.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/swap_wallet_list_service.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_address.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/l2_action_wallet_selector.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_address_input.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_simple_checkbox.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";
import "package:cake_wallet/entities/wallet_display_name.dart";


class SwapAddressSelectionModal extends StatefulWidget {
  const SwapAddressSelectionModal(
      {required this.isSelectingReceiver, required this.bloc, super.key});

  final bool isSelectingReceiver;
  final SwapBloc bloc;

  @override
  State<SwapAddressSelectionModal> createState() => _SwapAddressSelectionModalState();
}

class _SwapAddressSelectionModalState extends State<SwapAddressSelectionModal> {
  List<WalletInfo> items = [];
  Map<String, List<WalletInfoAddressInfo>> accounts = {};
  final addressController = TextEditingController();
  bool textEntered = false;
  ContactBase? _contact;

  bool _itemsLoaded = false;

  @override
  void initState() {
    super.initState();

    addressController.addListener(() {
      setState(() {
        textEntered = addressController.text.isNotEmpty;
      });
    });

    () async {
      if(widget.bloc.state case final SwapStateWithInputs s) {
        items = widget.isSelectingReceiver
            ? await SwapWalletListService.getWallets(s.payoutAmount.currency)
            : await SwapWalletListService.getDepositWallets(s.depositAmount.currency);
        if (widget.isSelectingReceiver) {
          for (final item in items) {
            if (await SwapWalletListService.accountAddresses(item) case final addresses?) {
              accounts[item.id] = addresses;
            }
          }
        }
      }

      setState(() {
        _itemsLoaded = true;
      });
    }.call();
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<SwapBloc, SwapState>(
      bloc: widget.bloc,
      builder: (context, state) {

        if(_itemsLoaded) {
          if(state case final SwapStateWithInputs s) {
            final currency = widget.isSelectingReceiver
                ? s.payoutAmount.currency
                : s.depositAmount.currency;
            return Container(
                decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
                child: SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ModalTopBar(
                        testId: "swap_address_selection_modal_top_bar",
                        title: widget.isSelectingReceiver
                            ? "${S.of(context).receive_to}..."
                            : "${S.of(context).send_from}...",
                        leadingIcon: Icon(Icons.close),
                        leadingSemanticLabel: S.of(context).close,onLeadingPressed: Navigator.of(context).pop,
                      ),
                      if (!widget.isSelectingReceiver && items.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              S.of(context).available_wallets,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                letterSpacing: -0.07,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18.0),
                          child: items.isEmpty
                              ? Center(
                              child: Text(
                                "${S.of(context).no_wallets_for} ${currency.fullName}.",
                                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ))
                              : ListView.builder(
                            padding: EdgeInsets.only(bottom: 12),
                            shrinkWrap: true,
                            controller: ModalScrollController.of(context),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];

                              final String currencyIconPath =
                              getCryptoCurrencyIconForWalletListItem(item.type);

                              if (!widget.isSelectingReceiver) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  child: TestId.merge("swap_wallet_picker_wallet_${index}_key",
                                      child: WalletRow(
                                        currencyIconPath: currencyIconPath,
                                        walletName: getIt.get<WalletDisplayNames>().groupName(item),
                                        onTap: () {
                                          widget.bloc.add(SourceChanged(InternalSwapSource(item)));
                                          Navigator.of(context).pop();
                                        },
                                      )),
                                );
                              }

                              final selected = s.payoutAddress is InternalWalletSwapAddress && (s.payoutAddress! as InternalWalletSwapAddress).walletInfo.internalId == item.internalId;

                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6.0),
                                child: SwapAddressSelectionModalRow(
                                  key: ValueKey("swap_wallet_picker_wallet_${index}_key"),
                                  wallet: item,
                                  iconPath: currencyIconPath,
                                  isSelected: selected,
                                  accounts: accounts[item.id],
                                  onAddressChosen: (address, accountName) {
                                    if (accountName == null) {
                                      widget.bloc.add(PayoutAddressChanged(InternalWalletSwapAddress(item)));
                                    } else {
                                      widget.bloc.add(PayoutAddressChanged(InternalAccountSwapAddress(
                                        address: address,
                                        accountName: accountName,
                                        walletName: getIt.get<WalletDisplayNames>().groupName(item),
                                      )));
                                    }
                                    Navigator.of(context).pop();
                                  },
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      Container(
                        height: 1,
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      ),
                      Padding(
                        padding: !widget.isSelectingReceiver
                            ? const EdgeInsets.fromLTRB(18, 24, 18, 32)
                            : const EdgeInsets.symmetric(horizontal: 24.0, vertical: 18),
                        child: !widget.isSelectingReceiver
                            ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            widget.bloc.add(const SourceChanged(ExternalSwapSource("")));
                            Navigator.of(context).pop();
                          },
                          child: Container(
                            height: 55,
                            decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surfaceContainer,
                                borderRadius: BorderRadius.circular(16)),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 10,
                              children: [
                                CakeImageWidget(
                                    imageUrl: "assets/new-ui/send_from_external.svg",
                                    colorFilter: ColorFilter.mode(
                                        Theme.of(context).colorScheme.primary, BlendMode.srcIn)),
                                Text(S.of(context).send_from_external,
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                        color: Theme.of(context).colorScheme.primary))
                              ],
                            ),
                          ),
                        )
                            : Row(
                          children: [
                            Flexible(
                              child: NewSendAddressInput(
                                addressController: addressController,
                                selectedCurrency: s.payoutAmount.currency,
                                onSelectedContact: (contact) => _contact = contact,
                                onEditingComplete: () {},
                                bottomPadding: true,
                              ),
                            ),
                            AnimatedScale(
                              alignment: Alignment.centerLeft,
                              scale: textEntered ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              child: Row(
                                children: [
                                  SizedBox(width: textEntered ? 8 : 0),
                                  GestureDetector(
                                    onTap: () {
                                      widget.bloc.add(PayoutAddressChanged(switch (_contact) {
                                        final contact? when contact.address == addressController.text =>
                                          ContactSwapAddress(contact),
                                        _ => ExternalSwapAddress(addressController.text),
                                      }));
                                      Navigator.of(context).pop();
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 200),
                                      curve: Curves.easeOutCubic,
                                      width: textEntered ? 48 : 0,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: Theme.of(context).colorScheme.primary,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.arrow_forward_ios,
                                        color: Theme.of(context).colorScheme.onPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          ],
                        ),
                      )
                    ],
                  ),
                ));
          }
        }
        return SizedBox.shrink();



      }
    );
}

class SwapAddressSelectionModalRow extends StatefulWidget {
  const SwapAddressSelectionModalRow(
      {required this.wallet, required this.iconPath, required this.isSelected, required this.onAddressChosen, super.key,
      this.accounts});

  final WalletInfo wallet;
  final String iconPath;
  final bool isSelected;
  final Function(String, String?) onAddressChosen;
  final List<WalletInfoAddressInfo>? accounts;

  @override
  State<SwapAddressSelectionModalRow> createState() => _SwapAddressSelectionModalRowState();
}

class _SwapAddressSelectionModalRowState extends State<SwapAddressSelectionModalRow> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) => Container(
      decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0),
        child: Column(
          children: [
            TestId.merge(TestId.fromKey(widget.key), child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (widget.accounts != null) {
                  setState(() {
                    _isExpanded = !_isExpanded;
                  });
                } else {
                  widget.onAddressChosen(widget.wallet.address, null);
                }
              },
              child: Container(
                height: 64,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      spacing: 12,
                      children: [
                        CakeImageWidget(imageUrl: widget.iconPath, width: 24, height: 24),
                        Text(
                          getIt.get<WalletDisplayNames>().groupName(widget.wallet),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    widget.accounts != null
                        ? AnimatedRotation(
                            duration: Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            turns: _isExpanded ? 0 : 0.5,
                            child: CakeImageWidget(
                              imageUrl: "assets/new-ui/dropdown_arrow.svg",
                              colorFilter: ColorFilter.mode(
                                  Theme.of(context).colorScheme.onSurfaceVariant, BlendMode.srcIn),
                            ))
                        : NewSimpleCheckbox(value: widget.isSelected, onChanged: (value) {}),
                  ],
                ),
              ),
            )),
            if (widget.accounts != null)
              AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (Widget child, Animation<double> animation) {
                    return SizeTransition(
                      sizeFactor: animation,
                      axisAlignment: -1.0,
                      child: child,
                    );
                  },
                  child: Container(
                    key: ValueKey(_isExpanded),
                    height: _isExpanded ? null : 0,
                    width: double.infinity,
                    child: Column(
                      children: widget.accounts!.map((item) {
                        return Column(
                          children: [
                            Container(
                              height: 1,
                              color: Theme.of(context).colorScheme.surfaceContainerHigh,
                            ),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                widget.onAddressChosen(item.address, item.label);
                              },
                              child: SizedBox(
                                height: 48,
                                child: Row(
                                  spacing: 12,
                                  children: [
                                    CakeImageWidget(
                                      imageUrl: "assets/new-ui/account.svg",
                                      colorFilter: ColorFilter.mode(
                                          Theme.of(context).colorScheme.onSurfaceVariant,
                                          BlendMode.srcIn),
                                    ),
                                    Text(item.label)
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ))
          ],
        ),
      ),
    );
}
