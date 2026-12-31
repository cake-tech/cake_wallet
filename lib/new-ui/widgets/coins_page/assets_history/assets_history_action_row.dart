import "package:flutter/material.dart";

class AssetsHistoryActionRow extends StatelessWidget {
  const AssetsHistoryActionRow({
    required this.title,
    required this.onPressed,
    required this.shape,
    super.key,
  });

  final String title;
  final VoidCallback onPressed;
  final ShapeBorder shape;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return MergeSemantics(
      child: Semantics(
        identifier: "assets_history_action_button_key",
        button: true,
        child: GestureDetector(
          key: const ValueKey("assets_history_action_button_key"),
          onTap: onPressed,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: theme.colorScheme.surfaceContainer, shape: shape),
            child: Text(
              title,
              style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary),
            ),
          ),
        ),
      ),
    );
  }
}
