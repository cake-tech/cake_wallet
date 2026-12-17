import "package:cake_wallet/core/wallet_network.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";

class HideNetworksDialog extends StatelessWidget {
  const HideNetworksDialog({required this.networks, super.key});

  final List<WalletType> networks;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Dialog(
      backgroundColor: colors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 24,
          children: [
            Text(
              S.of(context).hide_networks_confirmation,
              textAlign: TextAlign.center,
              style: textTheme.headlineMedium?.copyWith(letterSpacing: -0.09),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 10,
                  children: [for (final type in networks) _NetworkChip(type: type)],
                ),
              ),
            ),
            Text(
              S.of(context).revert_change_later,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                letterSpacing: -0.07,
              ),
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: NewPrimaryButton(
                    key: const ValueKey("hide_networks_dialog_continue_button_key"),
                    onPressed: () => Navigator.of(context).pop(true),
                    text: S.of(context).continue_text,
                    color: colors.primary,
                    textColor: colors.onPrimary,
                    labelStyle: textTheme.titleMedium?.copyWith(letterSpacing: -0.08),
                  ),
                ),
                Expanded(
                  child: NewPrimaryButton(
                    key: const ValueKey("hide_networks_dialog_cancel_button_key"),
                    onPressed: () => Navigator.of(context).pop(false),
                    text: S.of(context).cancel,
                    color: colors.surfaceContainer,
                    textColor: colors.primary,
                    labelStyle: textTheme.bodyLarge?.copyWith(letterSpacing: -0.08),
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

class _NetworkChip extends StatelessWidget {
  const _NetworkChip({required this.type});

  final WalletType type;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        CakeImageWidget(imageUrl: builtinNetworkIconPath(type), width: 24, height: 24),
        Flexible(
          child: Text(
            walletTypeToDisplayName(type),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(letterSpacing: -0.07),
          ),
        ),
      ],
    ),
  );
}
