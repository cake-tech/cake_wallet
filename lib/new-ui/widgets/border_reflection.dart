import "package:flutter/material.dart";

// Use as a foreground decoration over a border with the same [shape].
class BorderReflection extends Decoration {
  const BorderReflection({required this.shape});

  final ShapeBorder shape;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _BorderReflectionPainter(shape);
}

class _BorderReflectionPainter extends BoxPainter {
  const _BorderReflectionPainter(this.shape);

  final ShapeBorder shape;

  static const _width = 0.5;
  static const _gradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x3DFFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x1AFFFFFF)],
    stops: [0, 0.25, 0.75, 1],
  );

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width
      ..shader = _gradient.createShader(rect);

    canvas.drawPath(
      shape.getOuterPath(rect.deflate(_width / 2), textDirection: configuration.textDirection),
      paint,
    );
  }
}
