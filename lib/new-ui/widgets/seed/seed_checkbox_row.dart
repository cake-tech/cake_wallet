import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_simple_checkbox.dart";
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:flutter/material.dart";

class SeedCheckboxRow extends StatelessWidget {
  const SeedCheckboxRow({
    required this.iconPath,
    required this.text,
    required this.isChecked,
    required this.onChanged,
    this.testId,
    super.key,
  });

  final String iconPath;
  final String text;
  final bool isChecked;
  final ValueChanged<bool> onChanged;
  final String? testId;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          identifier: testId ?? TestId.fromKey(key),
          checked: isChecked,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(!isChecked),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              decoration: RoundedDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                spacing: 12,
                children: [
                  ExcludeSemantics(
                    child: CakeImageWidget(
                      imageUrl: iconPath,
                      width: 24,
                      height: 24,
                      colorFilter:
                          ColorFilter.mode(Theme.of(context).colorScheme.primary, BlendMode.srcIn),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      text,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            letterSpacing: -0.06,
                          ),
                    ),
                  ),
                  NewSimpleCheckbox(value: isChecked, onChanged: onChanged),
                ],
              ),
            ),
          ),
        ),
      );
}
