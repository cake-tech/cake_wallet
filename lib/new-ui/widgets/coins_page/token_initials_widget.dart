import "dart:math";

import "package:flutter/material.dart";

/// The first two letters of a token that has no picture
class TokenInitialsWidget extends StatelessWidget {
  const TokenInitialsWidget({
    required this.name,
    required this.size,
    required this.fontSize,
    super.key,
  });

  final String name;
  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            name.substring(0, min(2, name.length)),
            style: TextStyle(fontSize: fontSize, color: Theme.of(context).colorScheme.onPrimary),
          ),
        ),
      );
}
