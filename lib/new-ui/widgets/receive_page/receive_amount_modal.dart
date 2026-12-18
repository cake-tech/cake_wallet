import "dart:convert";

import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/receive/receive_bloc.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/token_image_widget.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_sheet.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/fiat_currency_picker_sheet.dart";
import "package:cake_wallet/new-ui/widgets/money/currency_symbol_text.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/utils/decimal_input_formatter.dart";
import "package:cw_core/amount/money.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_bloc/flutter_bloc.dart";

class ReceiveAmountModal extends StatefulWidget {
  const ReceiveAmountModal({
    required this.bloc,
    required this.amountAtOpen,
    required this.memoAtOpen,
    super.key,
  });

  final ReceiveBloc bloc;
  final Money? amountAtOpen;
  final String memoAtOpen;

  @override
  State<ReceiveAmountModal> createState() => _ReceiveAmountModalState();
}

class _ReceiveAmountModalState extends State<ReceiveAmountModal> {
  // The form is rebuilt when the input currency changes, the typed memo has to survive that
  late final TextEditingController _memoController;

  @override
  void initState() {
    super.initState();
    _memoController = TextEditingController(text: widget.memoAtOpen);
  }

  @override
  void dispose() {
    _memoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ReceiveBloc, ReceiveState>(
        bloc: widget.bloc,
        builder: (context, state) {
          if (state is! ReceiveLoaded) {
            return const SizedBox.shrink();
          }

          final amountAtOpenInInput =
              widget.amountAtOpen?.currency == state.inputCurrency ? widget.amountAtOpen : null;

          return _AmountForm(
            key: ValueKey(state.inputCurrency),
            bloc: widget.bloc,
            state: state,
            memoController: _memoController,
            initialAmount: state.amountInInputCurrency ?? amountAtOpenInInput,
            memoAtOpen: widget.memoAtOpen,
            useBaseUnit: BaseUnit.useBaseUnitOf(context, state.inputCurrency),
          );
        },
      );
}

class _AmountForm extends StatefulWidget {
  const _AmountForm({
    required this.bloc,
    required this.state,
    required this.memoController,
    required this.initialAmount,
    required this.memoAtOpen,
    required this.useBaseUnit,
    super.key,
  });

  final ReceiveBloc bloc;
  final ReceiveLoaded state;
  final TextEditingController memoController;
  final Money? initialAmount;
  final String memoAtOpen;
  final bool useBaseUnit;

  @override
  State<_AmountForm> createState() => _AmountFormState();
}

class _AmountFormState extends State<_AmountForm> {
  static const _maxInvoiceMemoBytes = 120;

  late final TextEditingController _amountController;
  late final Money? _seedAmount;

  @override
  void initState() {
    super.initState();
    _seedAmount = widget.initialAmount;
    _amountController = TextEditingController(
      text: widget.initialAmount?.toStringWithPrecision(useBaseUnit: widget.useBaseUnit) ?? "",
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  int get _inputDecimals => widget.useBaseUnit ? 0 : widget.state.inputCurrency.decimals;

  Money? _parseAmount(String raw) =>
      Money.tryParse(raw, widget.state.inputCurrency, isBaseUnit: widget.useBaseUnit);

  Future<void> _pickInputCurrency() => FiatCurrencyPickerSheet.show(
        context: context,
        selected: widget.state.inputCurrency,
        cryptoOption: widget.state.cryptoCurrency,
        onSelected: (fiat) => widget.bloc.add(InputCurrencySelected(fiat)),
        onCryptoSelected: (crypto) => widget.bloc.add(InputCurrencySelected(crypto)),
      );

  Future<void> _pickToken() => CurrencyPickerSheet.show(
        context: context,
        args: CurrencyPickerArgs(
          items: widget.bloc.receivableTokens,
          selected: widget.bloc.selectedToken(widget.state),
          onSelected: (currency) => widget.bloc.add(TokenSelected(currency)),
          symbolResolver: (c) => c.title,
        ),
      );

  String get _amountHint {
    if (_inputDecimals <= 0) {
      return "0";
    }
    final hintDecimals = _inputDecimals > 8 ? 8 : _inputDecimals;
    return "0.${"0" * hintDecimals}";
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        left: false,
        right: false,
        bottom: false,
        child: Container(
          margin: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            color: Theme.of(context).colorScheme.surface,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ModalTopBar(
                  testId: "receive_amount_modal",
                  title: S.of(context).set_amount,
                  onLeadingPressed: Navigator.of(context).pop,
                  leadingIcon: const Icon(Icons.close),
                  leadingSemanticLabel: S.of(context).close,
                ),
                Flexible(
                  child: SingleChildScrollView(
                    primary: false,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          if (widget.bloc.hasTokens) ...[
                            // The caption is reused as the picker's semantics label,
                            // so it must not be announced as a separate node.
                            ExcludeSemantics(child: Text(S.of(context).token)),
                            MergeSemantics(
                              child: Semantics(
                                button: true,
                                label: S.of(context).select_token,
                                child: GestureDetector(
                                  onTap: _pickToken,
                                  child: Container(
                                    height: 60,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.surfaceContainer,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 16),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            spacing: 8,
                                            children: [
                                              ExcludeSemantics(
                                                child: TokenImageWidget(
                                                  imageUrl: widget.state.cryptoCurrency.iconPath ?? "",
                                                  size: 32,
                                                ),
                                              ),
                                              CurrencySymbolText(widget.state.cryptoCurrency),
                                            ],
                                          ),
                                          ExcludeSemantics(
                                            child: RotatedBox(
                                              quarterTurns: 2,
                                              child: CakeImageWidget(
                                                imageUrl: "assets/new-ui/dropdown_arrow.svg",
                                                color: Theme.of(context).colorScheme.primary,
                                              ),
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
                          const SizedBox(),
                          // The caption is reused as the field's semantics label.
                          ExcludeSemantics(child: Text(S.of(context).amount)),
                          Row(
                            children: [
                              Expanded(
                                flex: 75,
                                child: Container(
                                  height: 60,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.surfaceContainer,
                                    borderRadius: const BorderRadius.only(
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
                                          decimal: _inputDecimals > 0,
                                        ),
                                        inputFormatters: [
                                          DecimalInputFormatter(
                                            maxDecimals: _inputDecimals,
                                          ),
                                        ],
                                        decoration: InputDecoration(
                                          hint: Text(
                                            _amountHint,
                                            textAlign: TextAlign.left,
                                            style: TextStyle(
                                              fontSize: 16,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.5),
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
                              Expanded(
                                flex: 25,
                                child: MergeSemantics(
                                  child: Semantics(
                                    button: true,
                                    label: S.of(context).select_fiat_currency_title,
                                    child: GestureDetector(
                                      onTap: widget.state.isSwitchingCurrency
                                          ? null
                                          : _pickInputCurrency,
                                      child: Container(
                                        height: 60,
                                        decoration: BoxDecoration(
                                          borderRadius: const BorderRadius.only(
                                            topRight: Radius.circular(18),
                                            bottomRight: Radius.circular(18),
                                          ),
                                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          spacing: 4,
                                          children: [
                                            if (widget.state.isSwitchingCurrency)
                                              const CupertinoActivityIndicator()
                                            else
                                              CurrencySymbolText(
                                                widget.state.inputCurrency,
                                                style: TextStyle(
                                                  color: Theme.of(context).colorScheme.onSurface,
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
                          if (widget.state.isLightning) ...[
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
                                    controller: widget.memoController,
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
                                    style: TextStyle(
                                      color: Theme.of(context).colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(),
                          NewPrimaryButton(
                            testId: "receive_amount_modal_continue_button_key",
                            text: S.of(context).continue_text,
                            disabled: widget.state.isSwitchingCurrency,
                            onPressed: () {
                              final raw = _amountController.text.trim();
                              final hasDigits = raw.contains(RegExp(r"\d"));
                              final amount = hasDigits ? _parseAmount(raw) : null;
                              if (hasDigits && amount == null) {
                                return;
                              }

                              final memo =
                                  _truncateUtf8(widget.memoController.text, _maxInvoiceMemoBytes);
                              if (amount != _seedAmount || memo != widget.memoAtOpen) {
                                widget.bloc.add(AmountChanged(amount, memo: memo));
                              }
                              Navigator.of(context).pop(true);
                            },
                            color: Theme.of(context).colorScheme.primary,
                            textColor: Theme.of(context).colorScheme.onPrimary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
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
