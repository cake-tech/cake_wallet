import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

// TODO(serhii): replace with the custom svg icon.
const _placeholderIconPath = "assets/new-ui/person_icon.svg";

const _gradientTopColor = Color(0xFF4EBEFF);
const _gradientBottomColor = Color(0xFF1D78FF);
const _iconScale = 0.5;
const _squareCornerRatio = 0.25;

enum ContactAvatarShape { circle, square }

class ContactAvatar extends StatelessWidget {
  const ContactAvatar({
    required this.size,
    super.key,
    this.imageUrl,
    this.shape = ContactAvatarShape.circle,
  });

  final double size;
  final String? imageUrl;
  final ContactAvatarShape shape;

  BorderRadius get _squareRadius => BorderRadius.circular(size * _squareCornerRatio);

  ShapeBorder get _border => switch (shape) {
    ContactAvatarShape.circle => const CircleBorder(),
    ContactAvatarShape.square => RoundedSuperellipseBorder(borderRadius: _squareRadius),
  };

  Widget _clip(Widget child) => switch (shape) {
    ContactAvatarShape.circle => ClipOval(child: child),
    ContactAvatarShape.square => ClipRSuperellipse(borderRadius: _squareRadius, child: child),
  };

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        shape: _border,
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_gradientTopColor, _gradientBottomColor],
        ),
      ),
      child: CakeImageWidget(
        imageUrl: _placeholderIconPath,
        width: size * _iconScale,
        height: size * _iconScale,
      ),
    );

    final url = imageUrl;
    if (url == null || url.isEmpty) return placeholder;

    return _clip(
      CakeImageWidget(
        imageUrl: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorWidget: placeholder,
      ),
    );
  }
}
