import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:flutter/material.dart";

class SparkExitOperatorsOnlineCard extends StatelessWidget {
  const SparkExitOperatorsOnlineCard({required this.onWithdraw, super.key});

  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: const ValueKey("spark_exit_operators_online_card_key"),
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
            S.of(context).spark_exit_operators_online_title,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          Text(S.of(context).spark_exit_operators_online_description, style: textTheme.bodyMedium),
          NewPrimaryButton(
            key: const ValueKey("spark_exit_go_to_withdraw_button_key"),
            onPressed: onWithdraw,
            text: S.of(context).spark_exit_go_to_withdraw,
            color: colorScheme.primary,
            textColor: colorScheme.onPrimary,
          ),
        ],
      ),
    );
  }
}
