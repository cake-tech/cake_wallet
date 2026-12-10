import "package:flutter/material.dart";

class OnramperCheckoutStatusView extends StatelessWidget {
  const OnramperCheckoutStatusView({
    required this.icon,
    required this.iconSemanticLabel,
    required this.title,
    required this.message,
    this.details = const [],
    super.key,
  });

  final IconData icon;
  final String iconSemanticLabel;
  final String title;
  final String message;

  final List<String> details;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 24,
      children: [
        Icon(icon, size: 48, semanticLabel: iconSemanticLabel),
        Column(
          spacing: 10,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
            ),
            Text(message, textAlign: TextAlign.center),
            for (final detail in details)
              SelectableText(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ],
    ),
  );
}
