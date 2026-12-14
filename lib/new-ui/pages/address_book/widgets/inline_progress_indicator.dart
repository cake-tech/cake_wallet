import "package:flutter/material.dart";

const _defaultSize = 18.0;
const _strokeWidth = 2.0;

class InlineProgressIndicator extends StatelessWidget {
  const InlineProgressIndicator({super.key, this.size = _defaultSize});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CircularProgressIndicator(strokeWidth: _strokeWidth),
  );
}
