import "package:flutter/material.dart";

class EnergyRentalStepHeader extends StatelessWidget {
  const EnergyRentalStepHeader({required this.step, required this.label, super.key});

  static const _stepCount = 2;

  final int step;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Row(
          spacing: 6,
          children: [
            for (int i = 1; i <= _stepCount; i++)
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= step ? colors.primary : colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
        Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}
