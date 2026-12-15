import "package:cake_wallet/themes/core/rounded_shapes.dart";
import 'package:flutter/material.dart';

class NewSimpleCheckbox extends StatelessWidget {
  const NewSimpleCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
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
        decoration: RoundedDecoration(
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
                size: 20,
              )
            : const SizedBox.shrink(),
      ),
      ),
    );
  }
}
