import "package:flutter/material.dart";

const _defaultSize = 32.0;
const _defaultIconSize = 18.0;

class CompactIconButton extends StatelessWidget {
  const CompactIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
    this.color,
    this.size = _defaultSize,
    this.iconSize = _defaultIconSize,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(
      icon,
      size: iconSize,
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    padding: EdgeInsets.zero,
    constraints: BoxConstraints.tightFor(width: size, height: size),
    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
  );
}
