import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/inline_progress_indicator.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_flow.dart";
import "package:cake_wallet/new-ui/widgets/modern_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:flutter/material.dart";

// TODO(serhii): localization.
const _backText = "Back";

const _actionsSpacing = 4.0;
const _loadingIndicatorSize = 18.0;

enum SheetTopBarLeading { auto, back, closePage, closeSheet }

class SheetTopBar extends StatelessWidget {
  const SheetTopBar({
    super.key,
    this.title = "",
    this.leading = SheetTopBarLeading.auto,
    this.actions = const [],
  });

  final String title;
  final SheetTopBarLeading leading;
  final List<Widget> actions;

  SheetTopBarLeading _resolveLeading(NavigatorState navigator) => switch (leading) {
    SheetTopBarLeading.auto =>
      navigator.canPop() ? SheetTopBarLeading.back : SheetTopBarLeading.closeSheet,
    _ => leading,
  };

  @override
  Widget build(BuildContext context) {
    final navigator = Navigator.of(context);
    final resolvedLeading = _resolveLeading(navigator);
    final isBack = resolvedLeading == SheetTopBarLeading.back;

    return ModalTopBar(
      title: title,
      leadingIcon: Icon(isBack ? Icons.arrow_back : Icons.close),
      leadingSemanticLabel: isBack ? _backText : S.of(context).close,
      onLeadingPressed: resolvedLeading == SheetTopBarLeading.closeSheet
          ? () => closeSheet(context)
          : navigator.pop,
      trailingWidget: actions.isEmpty
          ? null
          : Row(mainAxisSize: MainAxisSize.min, spacing: _actionsSpacing, children: actions),
    );
  }
}

class SheetTopBarButton extends StatelessWidget {
  const SheetTopBarButton({
    required this.icon,
    required this.semanticLabel,
    super.key,
    this.onPressed,
    this.isLoading = false,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final onPressed = this.onPressed;
    final isEnabled = onPressed != null && !isLoading;

    return Semantics(
      button: true,
      enabled: isEnabled,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: ModernButton(
          size: ModalTopBar.buttonSize,
          icon: isLoading
              ? const InlineProgressIndicator(size: _loadingIndicatorSize)
              : Icon(icon),
          iconColor: isEnabled ? null : Theme.of(context).colorScheme.onSurfaceVariant,
          onPressed: onPressed != null && !isLoading ? onPressed : () {},
        ),
      ),
    );
  }
}
