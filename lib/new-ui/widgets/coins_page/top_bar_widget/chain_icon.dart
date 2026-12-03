import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";

class ChainIcon extends StatelessWidget {
  const ChainIcon({
    required this.iconPath,
    required this.openChainSelection,
    this.isEnabled = true,
    super.key,
  });

  static const _containerRadius = 12.0;
  static const _iconRadius = 8.0;

  final String iconPath;
  final VoidCallback openChainSelection;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: isEnabled ? 1 : 0.5,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(_containerRadius),
            onTap: isEnabled
                ? () {
                    HapticFeedback.mediumImpact();
                    openChainSelection();
                  }
                : null,
            child: Container(
              height: 36,
              padding: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_containerRadius),
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(_iconRadius),
                    child: CakeImageWidget(
                      imageUrl: iconPath,
                      width: 28,
                      height: 28,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
        ),
      );
}
