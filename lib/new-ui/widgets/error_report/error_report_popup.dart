import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:flutter/material.dart";

/// Pops with true when the user wants to send a report.
class ErrorReportPopup extends StatelessWidget {
  const ErrorReportPopup({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 25,
                children: [
                  Text(
                    S.of(context).an_error_occurred,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Container(
                    width: 211,
                    height: 1,
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  ),
                  Column(
                    spacing: 12,
                    children: [
                      CakeImageWidget(
                        imageUrl: "assets/images/warning.svg",
                        width: 40,
                        height: 40,
                        color: context.currentTheme.customColors.warningOutlineColor,
                      ),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              color: context.currentTheme.customColors.warningOutlineColor,
                            ),
                      ),
                    ],
                  ),
                  Text.rich(
                    TextSpan(
                      text: "${S.of(context).send_report_question}\n",
                      children: [
                        TextSpan(
                          text: S.of(context).review_logs_before_sharing,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: _PillButton(
                          text: S.of(context).close,
                          color: Theme.of(context).colorScheme.primary,
                          textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                          onPressed: () => Navigator.of(context).pop(false),
                        ),
                      ),
                      Expanded(
                        child: _PillButton(
                          text: S.of(context).send_report,
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          textStyle: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                          onPressed: () => Navigator.of(context).pop(true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.text,
    required this.color,
    required this.textStyle,
    required this.onPressed,
  });

  final String text;
  final Color color;
  final TextStyle? textStyle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 52,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            backgroundColor: color,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          ),
          child: Text(text, style: textStyle, textAlign: TextAlign.center),
        ),
      );
}
