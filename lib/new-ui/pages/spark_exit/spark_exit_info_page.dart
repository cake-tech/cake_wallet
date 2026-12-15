import "package:cake_wallet/entities/spark_exit_quote.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/spark_exit/spark_exit_leaf_preparation_page.dart";
import "package:cake_wallet/new-ui/viewmodels/spark_exit/spark_exit_controller.dart";
import "package:cake_wallet/new-ui/widgets/animated_dropdown.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_checking_operators.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_operators_online_card.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_wait_warning.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:url_launcher/url_launcher.dart";

class SparkExitInfoPage extends StatefulWidget {
  const SparkExitInfoPage({
    required this.feeRate,
    required this.quoteExit,
    required this.mergeLeaves,
    required this.canReachSparkOperators,
    required this.onWithdraw,
    required this.onContinue,
    required this.onClose,
    super.key,
  });

  final int Function() feeRate;

  final Future<SparkExitQuote> Function(int feeRate, List<String>? leafIds, String? destination)
  quoteExit;

  final Future<bool> Function() mergeLeaves;

  final Future<bool> Function() canReachSparkOperators;

  final VoidCallback onWithdraw;

  final void Function({required bool isRebuild, required SparkExitController controller})
  onContinue;

  final VoidCallback onClose;

  @override
  State<SparkExitInfoPage> createState() => _SparkExitInfoPageState();
}

enum _SparkExitAccess { checking, withdrawInstead, open }

class _SparkExitInfoPageState extends State<SparkExitInfoPage> {
  static final _withdrawalsDocsUri = Uri.https("docs.spark.money", "/learn/withdrawals");

  late final SparkExitController _controller;

  bool? _operatorsReachable;

  var _simulatingOffline = false;

  SparkExitQuote? _quote;

  bool get _isOffline => _operatorsReachable == false || _simulatingOffline;

  _SparkExitAccess get _access {
    if (_quote?.isRebuild == true || _isOffline) {
      return _SparkExitAccess.open;
    }

    if (_operatorsReachable == null || _quote == null) {
      return _SparkExitAccess.checking;
    }

    return _SparkExitAccess.withdrawInstead;
  }

  @override
  void initState() {
    super.initState();
    _controller = SparkExitController(
      feeRate: widget.feeRate,
      quoteExit: widget.quoteExit,
      mergeLeaves: widget.mergeLeaves,
    )..requote();
    _controller.addListener(_onExitChanged);
    _checkOperators();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onExitChanged() => setState(() => _quote = _controller.quote ?? _quote);

  Future<void> _checkOperators() async {
    final reachable = await widget.canReachSparkOperators();

    if (mounted) {
      setState(() => _operatorsReachable = reachable);
    }
  }

  void _openLeafPreparation() => Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) => Material(child: SparkExitLeafPreparationPage(controller: _controller)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isRebuild = _quote?.isRebuild == true;
    final access = _access;

    return Column(
      children: [
        ModalTopBar(
          testId: "spark_exit_info_page_top_bar",
          title: isRebuild
              ? S.of(context).spark_exit_rebuild_title
              : S.of(context).spark_unilateral_exit_title,
          leadingIcon: const Icon(Icons.close),
          leadingSemanticLabel: S.of(context).close,
          onLeadingPressed: widget.onClose,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              spacing: 16,
              children: [
                if (access == _SparkExitAccess.checking) const SparkExitCheckingOperators(),
                if (access == _SparkExitAccess.withdrawInstead)
                  SparkExitOperatorsOnlineCard(onWithdraw: widget.onWithdraw),
                if (access == _SparkExitAccess.open) ...[
                  SparkExitWaitWarning(waitBlocks: _quote?.waitBlocks),
                  Text(
                    isRebuild
                        ? S.of(context).spark_exit_rebuild_description
                        : S.of(context).spark_unilateral_exit_description,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  Text(
                    S.of(context).spark_unilateral_exit_confirmation,
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
                if (access != _SparkExitAccess.checking && !isRebuild)
                  AnimatedDropdown(
                    key: const ValueKey("spark_exit_advanced_settings_key"),
                    dropdownText: S.of(context).advanced_settings,
                    content: ListItemRegularRowWidget(
                      keyValue: "",
                      testId: "spark_exit_leaf_preparation_row_key",
                      label: S.of(context).spark_exit_leaf_preparation,
                      subtitle: _isOffline
                          ? S.of(context).spark_exit_leaf_preparation_needs_online
                          : null,
                      foregroundColor: _isOffline
                          ? Theme.of(context).colorScheme.onSurfaceVariant
                          : null,
                      showArrow: !_isOffline,
                      onTap: _isOffline ? null : _openLeafPreparation,
                    ),
                  ),
                if (kDebugMode && _operatorsReachable == true && !isRebuild)
                  SwitchListTile.adaptive(
                    key: const ValueKey("spark_exit_simulate_offline_toggle_key"),
                    contentPadding: EdgeInsets.zero,
                    title: Text(S.of(context).spark_exit_simulate_offline),
                    value: _simulatingOffline,
                    onChanged: (value) => setState(() => _simulatingOffline = value),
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
                NewPrimaryButton(
                  key: const ValueKey("spark_unilateral_exit_learn_more_button_key"),
                  onPressed: _launchWithdrawalsDocs,
                  text: S.of(context).learn_more,
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  textColor: Theme.of(context).colorScheme.primary,
                ),
                if (access == _SparkExitAccess.open)
                  NewPrimaryButton(
                    key: const ValueKey("spark_unilateral_exit_continue_button_key"),
                    onPressed: () =>
                        widget.onContinue(isRebuild: isRebuild, controller: _controller),
                    disabled: _quote == null,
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

  Future<void> _launchWithdrawalsDocs() async {
    try {
      await launchUrl(_withdrawalsDocsUri, mode: LaunchMode.externalApplication);
    } catch (e) {
      printV("Failed to open Spark withdrawals docs: $e");
    }
  }
}
