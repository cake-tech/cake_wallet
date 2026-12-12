import "package:flutter/material.dart";

const _defaultTopSpacing = 18.0;
const _defaultContentPadding = EdgeInsets.fromLTRB(18, 0, 18, 18);
const _bottomPadding = EdgeInsets.fromLTRB(18, 12, 18, 12);

class SheetPageScaffold extends StatelessWidget {
  const SheetPageScaffold({
    required this.topBar,
    required this.body,
    super.key,
    this.bottom,
    this.topSpacing = _defaultTopSpacing,
    this.contentPadding = _defaultContentPadding,
  });

  final Widget topBar;
  final Widget body;
  final Widget? bottom;
  final double topSpacing;
  final EdgeInsets contentPadding;

  @override
  Widget build(BuildContext context) {
    final bottom = this.bottom;

    return Column(
      children: [
        topBar,
        SizedBox(height: topSpacing),
        Expanded(
          child: SingleChildScrollView(padding: contentPadding, child: body),
        ),
        if (bottom != null) Padding(padding: _bottomPadding, child: bottom),
      ],
    );
  }
}
