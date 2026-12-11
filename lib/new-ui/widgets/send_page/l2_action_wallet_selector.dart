import "dart:async";

import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/token_image_widget.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_address_input.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_send_external_modal.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_simple_checkbox.dart";
import "package:cake_wallet/view_model/contact_list/contact_list_view_model.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cake_wallet/view_model/wallet_switcher_view_model.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/evm_network.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

enum L2Actions { deposit, withdraw }

class L2ActionWalletSelector extends StatefulWidget {
  const L2ActionWalletSelector({
    required this.showOtherWallets,
    required this.sendViewModel,
    required this.action,
    required this.onSendInitiated,
    required this.contactListViewModel,
    required this.walletSwitcherViewModel,
    super.key,
  });

  final bool showOtherWallets;
  final SendViewModel sendViewModel;
  final L2Actions action;
  final VoidCallback onSendInitiated;
  final ContactListViewModel contactListViewModel;
  final WalletSwitcherViewModel walletSwitcherViewModel;

  @override
  State<L2ActionWalletSelector> createState() => _L2ActionWalletSelectorState();
}

class _L2ActionWalletSelectorState extends State<L2ActionWalletSelector> {
  final TextEditingController addressController = TextEditingController();
  List<WalletInfo> items = [];
  bool textEntered = false;
  int _selectedWalletIndex = 0;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.showOtherWallets) {
      () async {
        items.addAll(
          (await WalletInfo.getAll()).where(
            (item) =>
                item.type == widget.sendViewModel.walletType && item.hardwareWalletType == null,
          ),
        );
        items.sort((a, b) {
          if (a.name == widget.sendViewModel.wallet.name) {
            return -1;
          } else if (b.name == widget.sendViewModel.wallet.name) {
            return 1;
          }
          return 0;
        });
        setState(() {});
      }.call();
    }
    addressController.addListener(() {
      setState(() {
        textEntered = addressController.text.isNotEmpty;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ModalTopBar(
          testId: "l2_action_wallet_selector_top_bar",
          title: widget.action == L2Actions.deposit
              ? "${S.of(context).send_from}..."
              : "${S.of(context).receive_to}...",
          leadingIcon: const Icon(Icons.arrow_back_ios_new),
          leadingSemanticLabel: S.of(context).seed_alert_back,
          onLeadingPressed: Navigator.of(context).pop,
        ),
        Flexible(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                spacing: 12,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (!widget.showOtherWallets)
                    Column(spacing: 8, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(S.of(context).choose_wallet),
                      WalletRow(
                        isCurrent: true,
                        currencyIconPath: widget.sendViewModel.wallet.currency.iconPath ?? "",
                        chainId: widget.sendViewModel.wallet.chainId,
                        walletName: widget.sendViewModel.wallet.name,
                        onTap: () {
                          Navigator.of(context).push(CupertinoPageRoute(
                              builder: (context) => Material(
                                      child: L2ActionWalletSelector(
                                    showOtherWallets: true,
                                    sendViewModel: widget.sendViewModel,
                                    action: widget.action,
                                    onSendInitiated: widget.onSendInitiated,
                                    contactListViewModel: widget.contactListViewModel,
                                    walletSwitcherViewModel: widget.walletSwitcherViewModel,
                                  ))));
                        },
                      )
                    ]),
                  if (widget.showOtherWallets) ...[
                    Flexible(
                      child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: WalletRow(
                                currencyIconPath: getCryptoCurrencyIconForWalletListItem(
                                  item.type,
                                  chainId: item.chainId,
                                ),
                                chainId: item.chainId,
                                walletName: item.name,
                                isCurrent: item.name == widget.sendViewModel.wallet.name,
                                isSelected: _selectedWalletIndex == index && !textEntered,
                                onTap: () {
                                  setState(() {
                                    addressController.text = "";
                                    _selectedWalletIndex = index;
                                  });
                                },
                              ),
                            );
                          }),
                    ),
                    Column(
                      spacing: 12,
                      children: [
                        // Container(
                        //   height: 64,
                        //   decoration: BoxDecoration(
                        //     borderRadius: BorderRadius.circular(16),
                        //     color: Theme.of(context).colorScheme.surfaceContainer,
                        //   ),
                        //   child: Material(
                        //     borderRadius: BorderRadius.circular(16),
                        //     color: Colors.transparent,
                        //     child: InkWell(
                        //       borderRadius: BorderRadius.circular(16),
                        //       onTap: () {
                        //         Navigator.of(context).push(CupertinoPageRoute(
                        //             builder: (context) => Material(
                        //                 child: L2ActionWalletSelector(
                        //                     showOtherWallets: true,
                        //                     sendViewModel: widget.sendViewModel,
                        //                     action: widget.action,
                        //                     onSendInitiated: widget.onSendInitiated,
                        //                     contactListViewModel:
                        //                         widget.contactListViewModel,walletSwitcherViewModel: widget.walletSwitcherViewModel,))));
                        //       },
                        //       child: Padding(
                        //         padding: const EdgeInsets.symmetric(horizontal: 12.0),
                        //         child: Row(
                        //           spacing: 10,
                        //           children: [
                        //             SvgPicture.asset(
                        //               "assets/new-ui/select_wallet.svg",
                        //               colorFilter: ColorFilter.mode(
                        //                   Theme.of(context).colorScheme.primary,
                        //                   BlendMode.srcIn),
                        //             ),
                        //             Text(
                        //               S.of(context).select_other_wallet,
                        //               style: TextStyle(
                        //                   color: Theme.of(context).colorScheme.primary,fontWeight: FontWeight.w500,fontSize:15),
                        //             )
                        //           ],
                        //         ),
                        //       ),
                        //     ),
                        //   ),
                        // ),
                        if (widget.action == L2Actions.withdraw)
                          Row(
                            children: [
                              Flexible(
                                child: NewSendAddressInput(
                                    addressController: addressController,
                                    selectedCurrency: widget.sendViewModel.selectedCryptoCurrency,
                                    onEditingComplete: () {}),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                  Column(
                    spacing: 8,
                    children: [
                      if (widget.action == L2Actions.deposit && widget.showOtherWallets) ...[
                        Container(
                          height: 1,
                          color: Theme.of(context).colorScheme.onSurfaceVariant.withAlpha(64),
                        ),
                        const SizedBox(),
                        Container(
                          height: 52,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: Theme.of(context).colorScheme.surfaceContainer,
                          ),
                          child: Material(
                            borderRadius: BorderRadius.circular(16),
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                final output = widget.sendViewModel.outputs.first;
                                final isLitecoin =
                                    widget.sendViewModel.walletType == WalletType.litecoin;
                                Navigator.of(context, rootNavigator: true).pop();
                                showMaterialModalBottomSheet(
                                  context: context,
                                  useRootNavigator: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (context) => SwapSendExternalModal(
                                    pop:false,
                                    title: S.of(context).bitcoin_lightning_deposit,
                                    from: widget.sendViewModel.currency,
                                    to: isLitecoin ? CryptoCurrency.ltcmweb : CryptoCurrency.btcln,
                                    address: output.address,
                                    amount: output.cryptoAmount,
                                    uri: isLitecoin
                                        ? LitecoinURI(
                                            address: output.address, amount: output.cryptoAmount)
                                        : BitcoinURI(
                                            address: output.address, amount: output.cryptoAmount),
                                  ),
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  spacing: 10,
                                  children: [
                                    CakeImageWidget(
                                      imageUrl: "assets/new-ui/send_from_external.svg",
                                      colorFilter: ColorFilter.mode(
                                          Theme.of(context).colorScheme.primary, BlendMode.srcIn),
                                    ),
                                    Text(
                                      S.of(context).send_from_external,
                                      style: TextStyle(
                                        color: Theme.of(context).colorScheme.primary,
                                        fontWeight: FontWeight.w500,
                                        fontSize: 15,
                                      ),
                                    )
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      NewPrimaryButton(
                        onPressed: () async {
                          if (widget.sendViewModel.wallet.type == WalletType.bitcoin ||
                              widget.sendViewModel.wallet.type == WalletType.litecoin) {
                            if (widget.action == L2Actions.withdraw) {
                              widget.sendViewModel.outputs.first.address =
                                  bitcoin!.getUnusedSegwitAddress(widget.sendViewModel.wallet)!;
                            }

                            if (widget.showOtherWallets) {
                              if (widget.action == L2Actions.deposit) {
                                await _handleChangeWallet(items[_selectedWalletIndex]);
                              } else {
                                if (addressController.text.isNotEmpty ||
                                    items[_selectedWalletIndex].name !=
                                        widget.sendViewModel.wallet.name) {
                                  widget.sendViewModel.outputs.first.address =
                                      addressController.text.isNotEmpty
                                          ? addressController.text
                                          : items[_selectedWalletIndex].address;
                                }
                              }
                            }
                            widget.onSendInitiated();
                          }
                        },
                        text: S.of(context).continue_text,
                        color: Theme.of(context).colorScheme.primary,
                        textColor: Theme.of(context).colorScheme.onPrimary,
                        isLoading: _isLoading,
                      ),
                      const SizedBox()
                    ],
                  ),
                ],
              ),
            ),
          ),
        )
      ],
    );
  }

  Future<void> _handleChangeWallet(WalletInfo wallet) async {
    if (wallet == widget.sendViewModel.wallet) {
      return;
    }
    setState(() {
      _isLoading = true;
    });
    // this waits for the ui to animate nicely
    // if wallet switching is done alongside animations, they lag HARD
    await Future.delayed(const Duration(milliseconds: 500));
    widget.walletSwitcherViewModel.selectWallet(wallet);
    final success = await widget.walletSwitcherViewModel.switchToSelectedWallet();
    if (success) {
      await Future.delayed(const Duration(seconds: 2));
      await widget.sendViewModel.updateWalletBalance();
      if (bitcoin != null) {
        await bitcoin!.updateFeeRates(widget.sendViewModel.wallet);
      }
    }
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }
}

class WalletRow extends StatelessWidget {
  const WalletRow({
    required this.currencyIconPath,
    required this.walletName,
    required this.onTap,
    this.isLoading = false,
    this.isCurrent = false,
    this.isSelected,
    this.chainId,
    super.key,
  });

  final String currencyIconPath;
  final int? chainId;
  final String walletName;
  final VoidCallback onTap;
  final bool isCurrent;
  final bool isLoading;
  final bool? isSelected;

  @override
  Widget build(BuildContext context) {
    final addedNetwork = AddedNetworkCurrency.tryFromChainId(chainId);
    return MergeSemantics(child: Container(
      height: isCurrent ? 64 : 48,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Material(
        borderRadius: BorderRadius.circular(16),
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    if (addedNetwork == null)
                      TokenImageWidget(
                        imageUrl: currencyIconPath,
                        size: 24,
                      )
                    else
                      CakeImageWidget(
                        imageUrl: currencyIconPath,
                        width: 24,
                        height: 24,
                        isRoundedSquare: true,
                        isOutlined: true,
                        fallbackName: addedNetwork.networkName,
                      ),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(walletName),
                        if (isCurrent)
                          Text(
                            S.of(context).current_wallet,
                            style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.onSurfaceVariant),
                          )
                      ],
                    )
                  ],
                ),
                isSelected != null
                    ? NewSimpleCheckbox(value: isSelected!, onChanged: (val) {})
                    : SizedBox(
                        width: 16,
                        height: 16,
                        child: Center(
                          child: CakeImageWidget(
                            imageUrl: "assets/new-ui/arrow_right.svg",
                            width: 7,
                            height: 12,
                            colorFilter: ColorFilter.mode(
                              Theme.of(context).colorScheme.onSurfaceVariant,
                              BlendMode.srcIn,
                            ),
                          ),
                        ),
                      )
              ],
            ),
          ),
        ),
      ),
    ));
  }
}
