import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

class PopularNetworksStrip extends StatelessWidget {
  const PopularNetworksStrip({super.key});

  static const _iconPaths = [
    "assets/new-ui/network_icons/optimism.svg",
    "assets/new-ui/network_icons/hyperliquid.svg",
    "assets/new-ui/network_icons/arc.svg",
    "assets/new-ui/network_icons/monad.svg",
    "assets/new-ui/network_icons/plasma.svg",
    "assets/new-ui/network_icons/ink.svg",
    "assets/new-ui/network_icons/xlayer.svg",
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final iconRadius = BorderRadius.circular(7);

    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            for (final path in _iconPaths)
              Container(
                width: 24,
                height: 24,
                foregroundDecoration: BoxDecoration(
                  borderRadius: iconRadius,
                  border: Border.all(color: colors.onSurface),
                ),
                child: ClipRRect(
                  borderRadius: iconRadius,
                  child: CakeImageWidget(imageUrl: path, width: 24, height: 24),
                ),
              ),
            const CakeImageWidget(
              imageUrl: "assets/new-ui/network_add_tile.svg",
              width: 24,
              height: 24,
            ),
          ],
        ),
      ),
    );
  }
}
