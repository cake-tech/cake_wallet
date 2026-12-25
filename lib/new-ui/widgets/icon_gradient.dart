import "package:flutter/material.dart";

class IconGradient extends StatelessWidget {
  const IconGradient({required this.child, this.strength = 1, super.key});

  final Widget child;
  final double strength;

  static const _bottomOpacity = 0.7;

  static LinearGradient fade(Color color, {double strength = 1}) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color, color.withValues(alpha: 1 - (1 - _bottomOpacity) * strength)],
      );

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => fade(Colors.white, strength: strength).createShader(bounds),
        child: child,
      );
}
