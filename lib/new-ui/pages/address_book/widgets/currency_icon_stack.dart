import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";

const _defaultIconSize = 24.0;
const _defaultOverlap = 6.0;
const _defaultMaxIcons = 3;
const _overflowSpacing = 4.0;

class CurrencyIconStack extends StatelessWidget {
  const CurrencyIconStack({
    required this.currencies,
    super.key,
    this.iconSize = _defaultIconSize,
    this.overlap = _defaultOverlap,
    this.maxIcons = _defaultMaxIcons,
    this.showOverflowCount = true,
  });

  final List<CryptoCurrency> currencies;
  final double iconSize;
  final double overlap;
  final int maxIcons;
  final bool showOverflowCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = currencies.where((c) => c.iconPath != null).take(maxIcons).toList();
    final extra = currencies.length - shown.length;
    final step = iconSize - overlap;

    if (shown.isEmpty && (!showOverflowCount || extra <= 0)) return const SizedBox.shrink();

    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (shown.isNotEmpty)
            SizedBox(
              width: iconSize + (shown.length - 1) * step,
              height: iconSize,
              child: Stack(
                children: [
                  for (var i = 0; i < shown.length; i++)
                    Positioned(
                      left: i * step,
                      child: CakeImageWidget(
                        imageUrl: shown[i].iconPath,
                        width: iconSize,
                        height: iconSize,
                      ),
                    ),
                ],
              ),
            ),
          if (showOverflowCount && extra > 0) ...[
            const SizedBox(width: _overflowSpacing),
            Text(
              "+$extra",
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
