import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

class NFTImage extends StatelessWidget {
  const NFTImage({
    required this.imageUrl,
    required this.isHidden,
    required this.borderRadius,
    required this.badgeIconSize,
    super.key,
  });

  final String? imageUrl;
  final bool isHidden;
  final double borderRadius;
  final double badgeIconSize;

  static const _badgeColor = Color(0xD9000000);
  static const _badgeIconColor = Color(0xFF8C9FBB);

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: CakeImageWidget(imageUrl: imageUrl, borderRadius: borderRadius),
              ),
            ),
            if (isHidden)
              Positioned(
                left: 12,
                bottom: 12,
                child: Container(
                  padding: EdgeInsets.all(badgeIconSize / 3),
                  decoration: BoxDecoration(
                    color: _badgeColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: CakeImageWidget(
                    imageUrl: "assets/new-ui/hide.svg",
                    width: badgeIconSize,
                    height: badgeIconSize,
                    color: _badgeIconColor,
                  ),
                ),
              ),
          ],
        ),
      );
}
