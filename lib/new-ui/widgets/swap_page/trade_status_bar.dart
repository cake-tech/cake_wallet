import "package:cake_wallet/exchange/trade_display_status.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

class TradeStatusBar extends StatelessWidget {
  const TradeStatusBar({required this.status, super.key});

  static const double _width = 250;
  static const double _dotSize = 15;

  final TradeDisplayStatus status;

  List<TradeDisplayStatus> get _steps =>
      TradeDisplayStatus.values.where((step) => step.showOnBar && step.stepNumber != null).toList()
        ..sort((a, b) => a.stepNumber!.compareTo(b.stepNumber!));

  bool _reached(TradeDisplayStatus step) => step.stepNumber! <= (status.stepNumber ?? -1);

  Color _color(BuildContext context, bool reached) => reached
      ? Theme.of(context).colorScheme.primary
      : Theme.of(context).colorScheme.surfaceContainerHigh;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 15,
        children: [
          if (status.text != null)
            Container(
              padding: const EdgeInsets.only(left: 8, right: 12, top: 4, bottom: 4),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(500),
              ),
              child: Text(
                status.text!(S.of(context)),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
          SizedBox(
            width: _width,
            child: Column(
              spacing: 5,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Row(
                    children: [
                      for (final step in _steps) ...[
                        if (step != _steps.first)
                          Expanded(
                            child: Container(height: 5, color: _color(context, _reached(step))),
                          ),
                        Container(
                          width: _dotSize,
                          height: _dotSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _color(context, _reached(step)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final step in _steps)
                      CakeImageWidget(
                        imageUrl: step.iconPath,
                        width: 24,
                        height: 24,
                        colorFilter: ColorFilter.mode(
                          _reached(step)
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                          BlendMode.srcIn,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
}
