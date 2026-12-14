import 'package:cake_wallet/new-ui/widgets/modern_button.dart';
import 'package:flutter/material.dart';

void nothing() {}

class ModalTopBar extends StatelessWidget {
  ModalTopBar(
      {super.key,
      required this.title,
      this.subtitle,
      this.onLeadingPressed = nothing,
      this.onTrailingPressed = nothing,
      this.leadingIcon,
      this.trailingIcon,
      this.padding,
      this.bottomText,
      this.leadingWidget,
      this.trailingWidget,
      this.titleLeadingWidget,
      this.leadingSemanticLabel,
      this.trailingSemanticLabel,
      this.testId}) {
    if (leadingIcon != null && leadingWidget != null) {
      throw ArgumentError("Cannot have both leadingIcon and leadingWidget");
    }
    if (trailingIcon != null && trailingWidget != null) {
      throw ArgumentError("Cannot have both trailingIcon and trailingWidget");
    }
  }

  final String title;
  final String? subtitle;
  final String? bottomText;
  final VoidCallback onLeadingPressed;
  final VoidCallback onTrailingPressed;
  final Widget? leadingIcon;
  final EdgeInsets? padding;
  final Widget? trailingIcon;
  final Widget? leadingWidget;
  final Widget? trailingWidget;
  final Widget? titleLeadingWidget;

  /// Accessible name for the leading chrome button. Required (and must be
  /// non-empty) whenever a [leadingIcon] is supplied, because the icon alone
  /// does not say whether it closes the modal or goes back. Must be localized
  /// by the caller.
  final String? leadingSemanticLabel;

  /// Accessible name for the trailing chrome button. Required (and must be
  /// non-empty) whenever a [trailingIcon] is supplied. Must be localized by
  /// the caller.
  final String? trailingSemanticLabel;
  final String? testId;

  static const buttonSize = 36.0;

  @override
  Widget build(BuildContext context) {
    final hasBottomText = bottomText != null && bottomText!.isNotEmpty;
    final baseTestId = testId ?? "modal_top_bar";
    final titleContent = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Semantics(
            key: ValueKey(title),
            container: title.isNotEmpty,
            identifier: title.isNotEmpty ? "${baseTestId}_title_key" : null,
            header: title.isNotEmpty,
            // Android reads the heading from headingLevel since the
            // Flutter 3.41 engine; header: alone only covers iOS.
            headingLevel: title.isNotEmpty ? 1 : null,
            child: titleLeadingWidget == null
                ? Text(
                    title,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontSize: hasBottomText ? 16 : 18,
                        ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 12,
                    children: [
                      ExcludeSemantics(child: titleLeadingWidget),
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                fontSize: hasBottomText ? 16 : 18,
                              ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        if (hasBottomText)
          Text(
            bottomText!,
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
      ],
    );
    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: padding ?? EdgeInsets.all(18),
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: hasBottomText ? -4 : 6,
              left: titleLeadingWidget == null ? null : buttonSize + 8,
              right: titleLeadingWidget == null ? null : buttonSize + 8,
              child: Row(
                mainAxisSize: MainAxisSize.max,
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  if (titleLeadingWidget == null) titleContent else Expanded(child: titleContent),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(subtitle!,
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (leadingIcon != null || leadingWidget != null)
                  leadingIcon != null
                      ? ModernButton(
                          key: ValueKey(leadingIcon.hashCode),
                          size: buttonSize,
                          onPressed: onLeadingPressed,
                          icon: leadingIcon!,
                          semanticLabel: leadingSemanticLabel,
                          testId: "${baseTestId}_leading_key",
                          iconColor: Theme.of(context).colorScheme.onSurfaceVariant)
                      : leadingWidget!
                else
                  Container(width: buttonSize),
                if (trailingIcon != null || trailingWidget != null)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: trailingIcon != null
                        ? ModernButton(
                            key: ValueKey(trailingIcon.hashCode),
                            size: buttonSize,
                            onPressed: onTrailingPressed,
                            icon: trailingIcon!,
                            semanticLabel: trailingSemanticLabel,
                            testId: "${baseTestId}_trailing_key",
                          )
                        : trailingWidget!,
                  )
                else
                  Container(width: buttonSize),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
