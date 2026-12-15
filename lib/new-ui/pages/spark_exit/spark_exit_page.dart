import "package:cake_wallet/entities/spark_exit_choice.dart";
import "package:cake_wallet/entities/spark_exit_wait.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/spark_exit/spark_exit_controller.dart";
import "package:cake_wallet/new-ui/widgets/animated_dropdown.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_address_input.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_amount_input.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_wait_warning.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";

class SparkExitPage extends StatefulWidget {
  const SparkExitPage({
    required this.controller,
    required this.destination,
    required this.currencySymbol,
    required this.pickFeeRate,
    required this.onConfirmed,
    super.key,
  });

  final SparkExitController controller;

  final String? destination;

  final String currencySymbol;

  final Future<void> Function(BuildContext context) pickFeeRate;

  final ValueChanged<SparkExitChoice> onConfirmed;

  @override
  State<SparkExitPage> createState() => _SparkExitPageState();
}

class _SparkExitPageState extends State<SparkExitPage> {
  SparkExitController get _controller => widget.controller;
  late final TextEditingController _addressController;
  final _amountController = TextEditingController();

  int? _acknowledgedWaitBlocks;

  @override
  void initState() {
    super.initState();
    _addressController = TextEditingController(text: widget.destination ?? "");
    _controller
      ..destination = widget.destination
      ..requote();
    _controller.addListener(_onExitChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onExitChanged);
    _addressController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _onExitChanged() {
    final quote = _controller.quote;
    if (quote != null) {
      _amountController.text = quote.recoverableValue ?? "";

      final destination = quote.destination;
      if (destination != null) {
        _addressController.text = destination;
      }
    }

    setState(() {});
  }

  Future<void> _pickFeeRate() async {
    final before = _controller.feeRate();
    await widget.pickFeeRate(context);

    if (mounted && _controller.feeRate() != before) {
      _controller.requote();
    }
  }

  @override
  Widget build(BuildContext context) {
    final feeRate = _controller.feeRate();
    final quote = _controller.quote;
    final isMerging = _controller.isMerging;
    final isRebuild = quote?.isRebuild == true;
    final waitBlocks = quote?.waitBlocks;
    final needsAcknowledgement = waitBlocks != null && waitBlocks > 0;
    final failureMessage = quote?.failureMessage;
    final feeAmount = quote?.feeAmount;

    return Column(
      children: [
        ModalTopBar(
          testId: "spark_exit_page_top_bar",
          title: isRebuild
              ? S.of(context).spark_exit_rebuild_title
              : S.of(context).spark_unilateral_exit_title,
          leadingIcon: const Icon(Icons.arrow_back_ios_new),
          leadingSemanticLabel: S.of(context).seed_alert_back,
          onLeadingPressed: Navigator.of(context).pop,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              spacing: 24,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    ExcludeSemantics(child: Text(S.of(context).address_or_alias)),
                    NewSendAddressInput(
                      key: const ValueKey("spark_exit_address_input_key"),
                      addressController: _addressController,
                      selectedCurrency: CryptoCurrency.btc,
                      onEditingComplete: () {},
                      enabled: false,
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Text(S.of(context).amount),
                    NewSendAmountInput(
                      key: const ValueKey("spark_exit_amount_input_key"),
                      amountController: _amountController,
                      currency: widget.currencySymbol,
                      currencyIconPath: "",
                      hasPicker: false,
                      onPickerClicked: () {},
                      maxDecimals: CryptoCurrency.btc.decimals,
                      enabled: false,
                    ),
                    if (quote == null && !isMerging && !_controller.hasNoLeavesChosen)
                      const Center(
                        child: SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    if (failureMessage != null)
                      Text(
                        failureMessage,
                        key: const ValueKey("spark_exit_quote_failure_key"),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
                SparkExitWaitWarning(waitBlocks: waitBlocks),
                AnimatedDropdown(
                  key: const ValueKey("spark_exit_advanced_settings_key"),
                  dropdownText: S.of(context).advanced_settings,
                  content: ListItemRegularRowWidget(
                    keyValue: "",
                    testId: "spark_exit_fee_row_key",
                    label: S.of(context).fees,
                    subtitle: feeAmount == null
                        ? "$feeRate sat/vB"
                        : "~$feeAmount ($feeRate sat/vB)",
                    onTap: isMerging ? null : _pickFeeRate,
                  ),
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              spacing: 12,
              children: [
                if (needsAcknowledgement && quote?.isWorthExiting == true)
                  CheckboxListTile(
                    key: const ValueKey("spark_exit_wait_acknowledge_key"),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _acknowledgedWaitBlocks == waitBlocks,
                    onChanged: (checked) => setState(
                      () => _acknowledgedWaitBlocks = checked == true ? waitBlocks : null,
                    ),
                    title: Text(
                      S.of(context).spark_exit_wait_acknowledge(SparkExitWait.describe(waitBlocks)),
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                NewPrimaryButton(
                  key: const ValueKey("spark_unilateral_exit_continue_button_key"),
                  onPressed: () => widget.onConfirmed(
                    SparkExitChoice(
                      destination: quote!.destination!,
                      feeRate: feeRate,
                      leafIds: _controller.selectedLeafIds?.toList(),
                    ),
                  ),
                  disabled:
                      isMerging ||
                      _controller.hasNoLeavesChosen ||
                      quote?.isWorthExiting != true ||
                      (needsAcknowledgement && _acknowledgedWaitBlocks != waitBlocks),
                  text: S.of(context).continue_text,
                  color: Theme.of(context).colorScheme.primary,
                  textColor: Theme.of(context).colorScheme.onPrimary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
