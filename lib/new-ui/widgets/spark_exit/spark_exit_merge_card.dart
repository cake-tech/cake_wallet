import "package:cake_wallet/entities/spark_exit_quote.dart";
import "package:cake_wallet/entities/spark_exit_wait.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_merging_leaves.dart";
import "package:flutter/material.dart";

enum SparkExitMergeStatus { idle, merging, failed, merged }

class SparkExitMergeCard extends StatelessWidget {
  const SparkExitMergeCard({
    required this.status,
    required this.before,
    required this.after,
    required this.feeRate,
    required this.onMerge,
    super.key,
  });

  final SparkExitMergeStatus status;

  final SparkExitQuote before;

  final SparkExitQuote? after;

  final int feeRate;

  final VoidCallback onMerge;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: const ValueKey("spark_exit_merge_card_key"),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            S.of(context).spark_exit_merge_title,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          ...switch (status) {
            SparkExitMergeStatus.idle => [
              Text(
                S
                    .of(context)
                    .spark_exit_merge_description(
                      "${before.mergeableLeafCount}",
                      "${before.mergedLeafCount}",
                    ),
                style: textTheme.bodyMedium,
              ),
              Text(
                S.of(context).spark_exit_merge_caveat,
                style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              NewPrimaryButton(
                key: const ValueKey("spark_exit_merge_button_key"),
                onPressed: onMerge,
                text: S.of(context).spark_exit_merge_button,
                color: colorScheme.surface,
                textColor: colorScheme.primary,
              ),
            ],
            SparkExitMergeStatus.merging => [const Center(child: SparkExitMergingLeaves())],
            SparkExitMergeStatus.failed => [
              Text(
                S.of(context).spark_exit_merge_failed,
                key: const ValueKey("spark_exit_merge_failed_key"),
                style: textTheme.bodyMedium?.copyWith(color: colorScheme.error),
              ),
            ],
            SparkExitMergeStatus.merged => [
              _MergeComparison(before: before, after: after, feeRate: feeRate),
            ],
          },
        ],
      ),
    );
  }
}

class _MergeComparison extends StatelessWidget {
  const _MergeComparison({required this.before, required this.after, required this.feeRate});

  final SparkExitQuote before;
  final SparkExitQuote? after;
  final int feeRate;

  @override
  Widget build(BuildContext context) {
    final after = this.after;
    final textTheme = Theme.of(context).textTheme;
    final labelStyle = textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

    if (after == null) {
      return const Center(
        child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    TableRow row(String label, String Function(SparkExitQuote quote) valueOf) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(label, style: textTheme.bodyMedium),
        ),
        Text(valueOf(before), textAlign: TextAlign.end, style: textTheme.bodyMedium),
        Text(valueOf(after), textAlign: TextAlign.end, style: textTheme.bodyMedium),
      ],
    );

    return Column(
      key: const ValueKey("spark_exit_merge_comparison_key"),
      spacing: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(S.of(context).spark_exit_merge_compare_title("$feeRate"), style: labelStyle),
        Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {0: FlexColumnWidth(1.2), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
          children: [
            TableRow(
              children: [
                const SizedBox.shrink(),
                Text(
                  S.of(context).spark_exit_merge_before,
                  textAlign: TextAlign.end,
                  style: labelStyle,
                ),
                Text(
                  S.of(context).spark_exit_merge_after,
                  textAlign: TextAlign.end,
                  style: labelStyle,
                ),
              ],
            ),
            row(
              S.of(context).spark_exit_merge_pieces,
              (quote) => "${quote.leaves.length + quote.skipped.length}",
            ),
            row(S.of(context).spark_exit_merge_left_out, (quote) => "${quote.skipped.length}"),
            row(S.of(context).receive_amount, (quote) => quote.recoverableAmount ?? "-"),
            row(S.of(context).fee, (quote) => quote.feeAmount ?? "-"),
            row(S.of(context).spark_exit_merge_wait, (quote) {
              final waitBlocks = quote.waitBlocks;
              return waitBlocks == null ? "-" : SparkExitWait.describe(waitBlocks);
            }),
          ],
        ),
      ],
    );
  }
}
