import 'dart:convert';

import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_sheet.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/fiat_currency_picker_sheet.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/token_image_widget.dart';
import "package:cake_wallet/new-ui/widgets/money/currency_symbol_text.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text_field.dart";
import 'package:cake_wallet/new-ui/widgets/new_primary_button.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/view_model/wallet_address_list/wallet_address_list_view_model.dart';
import "package:cw_core/amount/money.dart";
import 'package:cw_core/crypto_currency.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import "package:mobx/mobx.dart";

class ReceiveAmountModal extends StatefulWidget {
  const ReceiveAmountModal(
      {super.key, required this.walletAddressListViewModel, required this.onSubmitted});

  final WalletAddressListViewModel walletAddressListViewModel;
  final Function(String) onSubmitted;

  @override
  State<ReceiveAmountModal> createState() => _ReceiveAmountModalState();
}

class _ReceiveAmountModalState extends State<ReceiveAmountModal> {
  static const _maxInvoiceMemoBytes = 120;

  late MoneyEditingController _amountController;
  final TextEditingController _memoController = TextEditingController();
  ReactionDisposer? _selectedCurrencyReactionDisposer;

  @override
  void initState() {
    super.initState();
    _amountController = MoneyEditingController(
      currency: widget.walletAddressListViewModel.selectedCurrency,
    );

    _selectedCurrencyReactionDisposer = reaction(
      (_) => widget.walletAddressListViewModel.selectedCurrency,
      (currency) => _amountController.currency = currency,
    );

    var amount = widget.walletAddressListViewModel.amount;
    if (widget.walletAddressListViewModel.selectedCurrency is FiatCurrency) {
      amount = widget.walletAddressListViewModel.fiatAmount;
    }

    if (_amountController.currency == amount?.currency) {
      _amountController.amount = amount;
    }

    if (widget.walletAddressListViewModel.isLightning) {
      _memoController.text = widget.walletAddressListViewModel.lightningMemo;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _memoController.dispose();
    _selectedCurrencyReactionDisposer?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      left: false,
      right: false,
      bottom: false,
      child: Container(
        margin: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          color: Theme.of(context).colorScheme.surface,
        ),
        child: SafeArea(
          top: false,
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
              Flexible(child: SingleChildScrollView(primary: false, child: Padding(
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
                                            child: TokenImageWidget(
                                              imageUrl: widget.walletAddressListViewModel
                                                      .tokenCurrency?.iconPath ??
                                                  widget.walletAddressListViewModel.currencies.first
                                                      .iconPath ??
                                                  "",
                                              size: 32,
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
                                    child: Observer(
                                      builder: (_) => MoneyTextField(
                                        currency:
                                            widget.walletAddressListViewModel.selectedCurrency,
                                        textAlign: TextAlign.left,
                                        textAlignVertical: TextAlignVertical.center,
                                        controller: _amountController,
                                        decoration: InputDecoration(
                                          hint: MoneyText(
                                            Money.zero(
                                              widget.walletAddressListViewModel.selectedCurrency,
                                            ),
                                            fractionalDigits: 8,
                                            trimZeros: false,
                                            showSymbol: false,
                                            isHiddenAmount: false,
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
                                        style: TextStyle(
                                          color: Theme.of(context).colorScheme.onSurface,
                                        ),
                                      ),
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
                                        builder: (_) => CurrencySymbolText(
                                          widget.walletAddressListViewModel.selectedCurrency,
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
                    if (widget.walletAddressListViewModel.isLightning) ...[
                      const SizedBox(),
                      ExcludeSemantics(child: Text(S.of(context).memo_optional)),
                      Container(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: MergeSemantics(
                          child: Semantics(
                            identifier: "receive_amount_modal_memo_textfield_key",
                            label: S.of(context).memo_optional,
                            child: TextField(
                              controller: _memoController,
                              minLines: 1,
                              maxLines: 3,
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.done,
                              inputFormatters: [
                                _Utf8LengthLimitingTextInputFormatter(_maxInvoiceMemoBytes),
                              ],
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                filled: true,
                                fillColor: Colors.transparent,
                              ),
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                            ),
                          ),
                        ),
                      ),
                    ],
                    SizedBox(),
                    NewPrimaryButton(
                      testId: "receive_amount_modal_continue_button_key",
                      text: S.of(context).continue_text,
                      onPressed: () {
                        if (double.tryParse(_amountController.text) != null) {
                          widget.walletAddressListViewModel.changeAmount(
                            _amountController.amount,
                            memo: _truncateUtf8(_memoController.text, _maxInvoiceMemoBytes),
                          );
                        }
                        Navigator.of(context).pop();
                      },
                      color: Theme.of(context).colorScheme.primary,
                      textColor: Theme.of(context).colorScheme.onPrimary,
                    )
                  ],
                ),
              )))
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

String _truncateUtf8(String text, int maxBytes) {
  var bytes = 0;
  return text.characters
      .takeWhile((character) => (bytes += utf8.encode(character).length) <= maxBytes)
      .string;
}

class _Utf8LengthLimitingTextInputFormatter extends TextInputFormatter {
  _Utf8LengthLimitingTextInputFormatter(this.maxBytes);

  final int maxBytes;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final fittingCharacters = _truncateUtf8(newValue.text, maxBytes).characters.length;
    if (fittingCharacters == newValue.text.characters.length) {
      return newValue;
    }

    return fittingCharacters == 0
        ? oldValue
        : LengthLimitingTextInputFormatter(fittingCharacters).formatEditUpdate(oldValue, newValue);
  }
}
