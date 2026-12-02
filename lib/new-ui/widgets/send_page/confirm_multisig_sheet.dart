import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cw_core/multisig/multisig_config.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter/material.dart";

class ConfirmMultisigSheet extends StatelessWidget {
  const ConfirmMultisigSheet({
    required this.threshold,
    required this.signers,
    required this.signedSigners,
    required this.onSign,
    required this.onConfirm,
    super.key,
  });

  final int threshold;
  final List<MultisigSigner> signers;
  final Set<MultisigSigner> signedSigners;
  final void Function(MultisigSigner signer) onSign;
  final VoidCallback onConfirm;

  int get _remainingSignatures => (threshold - signedSigners.length).clamp(0, threshold);

  String _deviceIconPath(HardwareWalletType type) {
    switch (type) {
      case HardwareWalletType.ledger:
        return "assets/new-ui/hardware_wallets/device_ledger_nano_x.svg";
      case HardwareWalletType.bitbox:
        return "assets/new-ui/hardware_wallets/device_bitbox.svg";
      case HardwareWalletType.trezor:
        return "assets/new-ui/hardware_wallets/device_trezor_safe_7.svg";
      default:
        return "assets/new-ui/hardware_wallet.svg";
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            color: Theme.of(context).colorScheme.surface,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ModalTopBar(
                title: "Multi-sig",
                onLeadingPressed: Navigator.of(context).pop,
                leadingIcon: const Icon(Icons.arrow_back_ios_new),
                leadingSemanticLabel: S.of(context).seed_alert_back,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                child: Column(
                  spacing: 6,
                  children: [
                    Text(
                      "$threshold of ${signers.length} signatures needed",
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                    ),
                    Text(
                      "Select device to proceed with the signature",
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: NewListSections(
                  sections: {
                    "": [
                      for (final signer in signers)
                        ListItemRegularRow(
                          keyValue:
                              "confirm_multisig_sheet_${signer.name}_${signer.hardwareWalletType}_row_key",
                          label: signer.name,
                          iconPath: _deviceIconPath(signer.hardwareWalletType),
                          iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
                          trailingText: signedSigners.contains(signer) ? null : "Sign",
                          showArrow: !signedSigners.contains(signer),
                          trailingWidget: signedSigners.contains(signer)
                              ? Icon(
                                  Icons.check,
                                  color: Theme.of(context).colorScheme.primary,
                                  size: 18,
                                )
                              : null,
                          onTap: signedSigners.contains(signer) ? null : () => onSign(signer),
                        ),
                    ],
                  },
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                child: _remainingSignatures > 0
                    ? _RemainingSignaturesBanner(remaining: _remainingSignatures)
                    : NewPrimaryButton(
                        key: const ValueKey("confirm_multisig_sheet_confirm_button_key"),
                        onPressed: onConfirm,
                        text: S.of(context).confirm_transaction,
                        color: Theme.of(context).colorScheme.primary,
                        textColor: Theme.of(context).colorScheme.onPrimary,
                      ),
              ),
            ],
          ),
        ),
      );
}

class _RemainingSignaturesBanner extends StatelessWidget {
  const _RemainingSignaturesBanner({required this.remaining});

  final int remaining;

  @override
  Widget build(BuildContext context) => Container(
        height: 52,
        decoration: ShapeDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 10,
          children: [
            Icon(
              Icons.check_box_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            Text(
              "$remaining more signature${remaining == 1 ? "" : "s"} needed",
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      );
}
