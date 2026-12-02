import "dart:math";

import "package:cake_wallet/new-ui/widgets/icon_gradient.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";

class CoinActionButton extends StatelessWidget {
  const CoinActionButton({
    required this.icon,
    required this.label,
    required this.action,
    super.key,
    this.gradientColors,
    this.testId,
  });

  final Widget icon;
  final String label;
  final VoidCallback action;
  final List<Color>? gradientColors;
  final String? testId;

  static const sizeFactor = 0.16;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context).width * sizeFactor;
    final double effectiveSize = min(size, 80);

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
                color: Theme.of(context).colorScheme.surfaceContainer,
                gradient: gradientColors == null
                    ? null
                    : LinearGradient(
                        colors: gradientColors!,
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                border: Border.all(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  width: 0.5,
                ),
              ),
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  action();
                },
                icon: ExcludeSemantics(
                  child: gradientColors == null ? IconGradient(child: icon) : icon,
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
