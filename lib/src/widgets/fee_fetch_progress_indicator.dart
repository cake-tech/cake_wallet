import "package:cake_wallet/generated/i18n.dart";
import "package:flutter/material.dart";

/// A small ring progress indicator with a "resolved/total" count next to it.
class FeeFetchProgressIndicator extends StatelessWidget {
  const FeeFetchProgressIndicator({
    required this.resolved,
    required this.total,
    this.diameter = 20,
    super.key,
  });

  final int resolved;
  final int total;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final hasCount = total > 0;
    final count = "$resolved/$total";

    return Semantics(
      label: S.of(context).loading,
      value: hasCount ? count : null,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (hasCount)
            Text(
              count,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          SizedBox.square(
            dimension: diameter,
            child: CircularProgressIndicator(
              value: hasCount && resolved > 0 ? resolved / total : null,
              strokeWidth: 2,
              color: const Color(0xFFFFB84E),
              backgroundColor: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ],
      ),
    );
  }
}
