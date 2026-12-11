import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cw_core/evm_network.dart";
import "package:flutter/material.dart";

class EnableNetworkDialog extends StatelessWidget {
  const EnableNetworkDialog({required this.network, super.key});

  final EvmNetwork network;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Dialog(
      backgroundColor: colors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 24,
          children: [
            Text(
              S.of(context).enable_network_question,
              textAlign: TextAlign.center,
              style: textTheme.headlineMedium?.copyWith(letterSpacing: -0.09),
            ),
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                spacing: 10,
                children: [
                  CakeImageWidget(
                    imageUrl: network.iconUrl,
                    width: 24,
                    height: 24,
                    isRoundedSquare: true,
                    isOutlined: true,
                    fallbackName: network.name,
                  ),
                  Expanded(
                    child: Text(
                      network.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(letterSpacing: -0.07),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              S.of(context).enable_network_disclaimer,
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                letterSpacing: -0.06,
              ),
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: NewPrimaryButton(
                    key: const ValueKey("enable_network_dialog_cancel_button_key"),
                    onPressed: () => Navigator.of(context).pop(false),
                    text: S.of(context).cancel,
                    color: colors.surfaceContainer,
                    textColor: colors.primary,
                    labelStyle: textTheme.bodyLarge?.copyWith(letterSpacing: -0.08),
                  ),
                ),
                Expanded(
                  child: NewPrimaryButton(
                    key: const ValueKey("enable_network_dialog_continue_button_key"),
                    onPressed: () => Navigator.of(context).pop(true),
                    text: S.of(context).continue_text,
                    color: colors.primary,
                    textColor: colors.onPrimary,
                    labelStyle: textTheme.titleMedium?.copyWith(letterSpacing: -0.08),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
