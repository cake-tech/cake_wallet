import "package:flutter/material.dart";

class ActionSurface extends StatelessWidget {
  const ActionSurface({required this.shape, required this.child, super.key});

  final OutlinedBorder shape;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: ShapeDecoration(
        color: colors.surfaceContainer,
        shape: shape.copyWith(
          side: BorderSide(color: colors.surfaceContainerHighest, width: _strokeWidth),
        ),
      ),
      foregroundDecoration: _BorderReflection(shape: shape),
      child: child,
    );
  }
}

const _strokeWidth = 0.5;

class _BorderReflection extends Decoration {
  const _BorderReflection({required this.shape});

  final ShapeBorder shape;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _BorderReflectionPainter(shape);

  @override
  bool operator ==(Object other) => other is _BorderReflection && other.shape == shape;

  @override
  int get hashCode => shape.hashCode;
}

class _BorderReflectionPainter extends BoxPainter {
  const _BorderReflectionPainter(this.shape);

  final ShapeBorder shape;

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
      ..strokeWidth = _strokeWidth
      ..shader = _gradient.createShader(rect);

    canvas.drawPath(
      shape.getOuterPath(rect.deflate(_strokeWidth / 2), textDirection: configuration.textDirection),
      paint,
    );
  }
}
