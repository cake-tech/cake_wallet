import "package:flutter/material.dart";

const _fontSize = 12.0;
const _bottomSpacing = 12.0;

class ListSectionHeader extends StatelessWidget {
  const ListSectionHeader(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: _bottomSpacing),
    child: Text(
      text,
      style: TextStyle(
        fontSize: _fontSize,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}
