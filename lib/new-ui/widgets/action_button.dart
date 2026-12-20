import "dart:math";

import "package:cake_wallet/new-ui/widgets/border_reflection.dart";
import "package:cake_wallet/new-ui/widgets/icon_gradient.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:flutter/material.dart";

class ActionButton extends StatelessWidget {
  const ActionButton({
    required this.svgPath,
    required this.label,
    required this.onPressed,
    super.key,
    this.iconColor,
    this.backgroundColor,
    this.backgroundGradient,
    this.testId,
    this.maxSize = 60,
  });

  final String svgPath;
  final String label;
  final VoidCallback onPressed;
  final Color? iconColor;
  final Color? backgroundColor;
  final Gradient? backgroundGradient;
  final String? testId;
  final double maxSize;

  static const sizeFactor = 0.16;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context).width * sizeFactor;
    final double effectiveSize = min(size, maxSize);
    final hasBorder = backgroundColor == null && backgroundGradient == null;
    final icon = CakeImageWidget(
      imageUrl: svgPath,
      width: 32,
      height: 32,
      colorFilter: ColorFilter.mode(
        iconColor ?? Theme.of(context).colorScheme.primary,
        BlendMode.srcIn,
      ),
    );

    // The caption below the circle is the accessible name, so it is excluded
    // from the semantics tree to keep this a single button node.
    return MergeSemantics(
      child: Semantics(
        identifier: testId ?? TestId.fromKey(key),
        button: true,
        label: label,
        child: Column(
          children: [
            Container(
              width: effectiveSize,
              height: effectiveSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: backgroundColor ?? Theme.of(context).colorScheme.surfaceContainer,
                gradient: backgroundGradient,
                border: hasBorder
                    ? Border.all(
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        width: 0.5,
                      )
                    : null,
              ),
              foregroundDecoration:
                  hasBorder ? const BorderReflection(shape: CircleBorder()) : null,
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: onPressed,
                icon: ExcludeSemantics(
                  child: iconColor == null ? IconGradient(child: icon) : icon,
                ),
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ExcludeSemantics(
                // Long translations (Tamil "பரிமாற்றம்", "ஸ்கேன் செய்யவும்")
                // were wider than the circle and pushed the row past the
                // screen edge; keep the caption inside the button's width.
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: effectiveSize + 12),
                  child: Text(
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                    label,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
