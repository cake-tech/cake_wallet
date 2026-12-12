import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:flutter/material.dart';

class SwapModalHeader extends StatelessWidget {
  const SwapModalHeader(
      {super.key, required this.fromIconPath, required this.toIconPath, this.title});

  final String fromIconPath;
  final String toIconPath;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 8,
      children: [
        SwapCoinIcons(fromIconPath: fromIconPath, toIconPath: toIconPath, size: 36),
        Text(
          title ?? S.of(context).swap,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
        )
      ],
    );
  }
}

class SwapCoinIcons extends StatelessWidget {
  const SwapCoinIcons({
    super.key,
    required this.fromIconPath,
    required this.toIconPath,
    required this.size,
  });

  final String fromIconPath;
  final String toIconPath;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: size,
        width: size,
        child: Stack(
          children: [
            CakeImageWidget(imageUrl: fromIconPath, width: size * 2 / 3, height: size * 2 / 3),
            Positioned(
              top: size / 3,
              left: size / 3,
              child: CakeImageWidget(imageUrl: toIconPath, width: size * 2 / 3, height: size * 2 / 3),
            ),
          ],
        ),
      );
}
