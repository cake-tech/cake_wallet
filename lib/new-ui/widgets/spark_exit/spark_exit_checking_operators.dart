import "package:cake_wallet/generated/i18n.dart";
import "package:flutter/material.dart";

class SparkExitCheckingOperators extends StatelessWidget {
  const SparkExitCheckingOperators({super.key});

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey("spark_exit_checking_operators_key"),
    spacing: 8,
    children: [
      const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
      Text(
        S.of(context).spark_exit_checking_operators,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ],
  );
}
