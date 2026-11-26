import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_sheet.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/fiat_currency_picker_sheet.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/token_image_widget.dart';
import 'package:cake_wallet/new-ui/widgets/new_primary_button.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/utils/decimal_input_formatter.dart';
import 'package:cake_wallet/view_model/wallet_address_list/wallet_address_list_view_model.dart';
import 'package:cw_core/crypto_currency.dart';
import "package:cw_core/evm_network.dart";
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

class ReceiveAmountModal extends StatefulWidget {
  const ReceiveAmountModal(
      {super.key, required this.walletAddressListViewModel, required this.onSubmitted});

  final WalletAddressListViewModel walletAddressListViewModel;
  final Function(String) onSubmitted;

  @override
  State<ReceiveAmountModal> createState() => _ReceiveAmountModalState();
}

class _ReceiveAmountModalState extends State<ReceiveAmountModal> {
  final TextEditingController _amountController = TextEditingController();

  AddedNetworkCurrency? get _networkIconNative => AddedNetworkCurrency.tryWithNetworkIcon(
        widget.walletAddressListViewModel.tokenCurrency ??
            widget.walletAddressListViewModel.wallet.currency,
      );

  @override
  void initState() {
    super.initState();
    if (widget.walletAddressListViewModel.selectedCurrency is FiatCurrency) {
      _amountController.text = widget.walletAddressListViewModel.fiatAmount;
    } else {
      _amountController.text = widget.walletAddressListViewModel.displayAmount;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            color: Theme.of(context).colorScheme.surface,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ModalTopBar(
                title: S.of(context).set_amount,
                onLeadingPressed: Navigator.of(context).pop,
                onTrailingPressed: () {},
                leadingIcon: Icon(Icons.close),
                leadingSemanticLabel: S.of(context).close,
                testId: "receive_amount_modal",
              ),
              Padding(
                padding: const EdgeInsets.all(18.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    if (widget.walletAddressListViewModel.hasTokensList) ...[
                      // The caption is reused as the picker's semantics label,
                      // so it must not be announced as a separate node.
                      ExcludeSemantics(child: Text(S.of(context).token)),
                      MergeSemantics(
                        child: Semantics(
                          button: true,
                          label: S.of(context).select_token,
                          child: GestureDetector(
                            onTap: () {
                              _presentTokenCurrencyPicker(context);
                            },
                            child: Observer(
                              builder: (_) => Container(
                                height: 60,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surfaceContainer,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.max,
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        spacing: 8,
                                        children: [
                                          ExcludeSemantics(
                                            child: _networkIconNative == null
                                                ? TokenImageWidget(
                                                    imageUrl: widget.walletAddressListViewModel
                                                            .tokenCurrency?.iconPath ??
                                                        widget.walletAddressListViewModel.currencies
                                                            .first.iconPath ??
                                                        "",
                                                    size: 32,
                                                  )
                                                : CakeImageWidget(
                                                    imageUrl: _networkIconNative?.iconPath,
                                                    width: 32,
                                                    height: 32,
                                                    isRoundedSquare: true,
                                                    isOutlined: _networkIconNative != null,
                                                    fallbackName: _networkIconNative?.fullName,
                                                  ),
                                          ),
                                          Text((widget.walletAddressListViewModel.tokenCurrency ??
                                                  widget.walletAddressListViewModel.currencies.first
                                                      as CryptoCurrency)
                                              .title
                                              .toUpperCase())
                                        ],
                                      ),
                                      ExcludeSemantics(
                                        child: RotatedBox(
                                            quarterTurns: 2,
                                            child: CakeImageWidget(
                                                imageUrl: "assets/new-ui/dropdown_arrow.svg", color: Theme.of(context).colorScheme.primary,)),
                                      )
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    SizedBox(),
                    // The caption is reused as the field's semantics label.
                    ExcludeSemantics(child: Text(S.of(context).amount)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 75,
                          child: AnimatedContainer(
                            duration: Duration(milliseconds: 300),
                            height: 60,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainer,
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(16),
                                bottomLeft: Radius.circular(16),
                              ),
                              border: Border.all(
                                color: Theme.of(context).colorScheme.surfaceContainer,
                                width: 2,
                              ),
                            ),
                            child: MergeSemantics(
                              child: Semantics(
                                identifier: "receive_amount_modal_amount_textfield_key",
                                label: S.of(context).receive_amount,
                                child: TextField(
                                  textAlign: TextAlign.left,
                                  textAlignVertical: TextAlignVertical.center,
                                  controller: _amountController,
                                  keyboardType: TextInputType.numberWithOptions(
                                    signed: false,
                                    decimal:
                                        widget.walletAddressListViewModel.selectedCurrencyDecimals >
                                            0,
                                  ),
                                  inputFormatters: [
                                    DecimalInputFormatter(
                                      maxDecimals:
                                          widget.walletAddressListViewModel.selectedCurrencyDecimals,
                                    ),
                                  ],
                                  decoration: InputDecoration(
                                    hint: Text(
                                      widget.walletAddressListViewModel.useSatoshi
                                          ? "0"
                                          : "0.00000000",
                                      textAlign: TextAlign.left,
                                      style: TextStyle(
                                        fontSize: 16,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface.withValues(alpha: 0.5),
                                      ),
                                    ),
                                    border: InputBorder.none,
                                    filled: true,
                                    fillColor: Colors.transparent,
                                  ),
                                  style:
                                      TextStyle(color: Theme.of(context).colorScheme.onSurface),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 25,
                          child: MergeSemantics(
                            child: Semantics(
                              button: true,
                              label: S.of(context).select_fiat_currency_title,
                              child: GestureDetector(
                                onTap: () {
                                  _presentFiatCurrencyPicker(context);
                                },
                                child: Container(
                                  height: 60,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.only(
                                      topLeft: Radius.circular(0),
                                      bottomLeft: Radius.circular(0),
                                      topRight: Radius.circular(18),
                                      bottomRight: Radius.circular(18),
                                    ),
                                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    spacing: 4.0,
                                    children: [
                                      Observer(
                                        builder: (_) => Text(
                                          widget.walletAddressListViewModel.selectedCurrencySymbol,
                                          style: TextStyle(
                                            color: Theme.of(context).colorScheme.onSurface,
                                          ),
                                        ),
                                      ),
                                      ExcludeSemantics(
                                        child: Icon(
                                          Icons.keyboard_arrow_down,
                                          color: Theme.of(context).colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(),
                    NewPrimaryButton(
                      testId: "receive_amount_modal_continue_button_key",
                      text: S.of(context).continue_text,
                      onPressed: () {
                        if (double.tryParse(_amountController.text) != null) {
                          widget.walletAddressListViewModel.changeAmount(_amountController.text);
                        }
                        Navigator.of(context).pop();
                      },
                      color: Theme.of(context).colorScheme.primary,
                      textColor: Theme.of(context).colorScheme.onPrimary,
                    )
                  ],
                ),
              )
            ],
          ),
        ),
      ),
    );
  }

  void _presentTokenCurrencyPicker(BuildContext context) {
    final items =
        widget.walletAddressListViewModel.tokenCurrencies.whereType<CryptoCurrency>().toList();
    CurrencyPickerSheet.show(
      context: context,
      args: CurrencyPickerArgs(
        items: items,
        selected: widget.walletAddressListViewModel.tokenCurrency,
        onSelected: widget.walletAddressListViewModel.setTokenCurrency,
        symbolResolver: widget.walletAddressListViewModel.amountParsingProxy.getCryptoSymbol,
      ),
    );
  }

  void _presentFiatCurrencyPicker(BuildContext context) {
    final selected = widget.walletAddressListViewModel.selectedCurrency;
    final cryptoOption =
        widget.walletAddressListViewModel.currencies.whereType<CryptoCurrency>().firstOrNull;
    FiatCurrencyPickerSheet.show(
      context: context,
      selected: selected,
      cryptoOption: cryptoOption,
      onSelected: widget.walletAddressListViewModel.selectCurrency,
      onCryptoSelected: widget.walletAddressListViewModel.selectCurrency,
    );
  }
}
