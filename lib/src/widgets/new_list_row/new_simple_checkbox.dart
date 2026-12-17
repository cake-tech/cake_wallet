import 'package:flutter/material.dart';

class NewSimpleCheckbox extends StatelessWidget {
  const NewSimpleCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.checkIconSize = 20,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final double checkIconSize;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      checked: value,
      label: semanticLabel,
      child: GestureDetector(
      onTap: () {
        onChanged(!value);
      },
      child: Container(
        decoration: BoxDecoration(
          color: value
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).brightness == Brightness.light
                  ? Theme.of(context).colorScheme.onSurfaceVariant.withAlpha(80)
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.all(Radius.circular(50)),
        ),
        height: 24,
        width: 24,
        child: value
            ? Icon(
                Icons.check,
                color: Theme.of(context).colorScheme.onPrimary,
                size: checkIconSize,
              )
            : const SizedBox.shrink(),
      ),
      ),
    );
  }
}
