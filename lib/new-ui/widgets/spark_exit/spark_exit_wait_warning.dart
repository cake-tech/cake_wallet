import "package:cake_wallet/entities/spark_exit_wait.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:flutter/material.dart";

class SparkExitWaitWarning extends StatelessWidget {
  const SparkExitWaitWarning({required this.waitBlocks, super.key});

  final int? waitBlocks;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final waitBlocks = this.waitBlocks;

    return Container(
      key: const ValueKey("spark_exit_wait_warning_key"),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Icon(
            Icons.hourglass_top_rounded,
            color: colorScheme.onErrorContainer,
            semanticLabel: S.of(context).spark_exit_wait_title,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  waitBlocks == null
                      ? S.of(context).spark_exit_wait_title
                      : S
                            .of(context)
                            .spark_exit_wait_title_known(SparkExitWait.describe(waitBlocks)),
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  waitBlocks == null
                      ? S.of(context).spark_exit_wait_unknown
                      : S.of(context).spark_exit_wait_known("$waitBlocks"),
                  style: textTheme.bodySmall?.copyWith(color: colorScheme.onErrorContainer),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
