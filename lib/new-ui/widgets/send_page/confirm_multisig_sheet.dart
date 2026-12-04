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
            child: _Header(threshold: threshold, signerCount: signers.length),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: NewListSections(
              sections: {
                "": [
                  for (final signer in signers)
                    _signerRow(context, signer, isSigned: signedSigners.contains(signer)),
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

  ListItemRegularRow _signerRow(
    BuildContext context,
    MultisigSigner signer, {
    required bool isSigned,
  }) => ListItemRegularRow(
    keyValue: "confirm_multisig_sheet_${signer.name}_${signer.hardwareWalletType}_row_key",
    label: signer.name,
    iconPath: _deviceIconPath(signer.hardwareWalletType),
    iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
    trailingText: isSigned ? null : "Sign",
    showArrow: !isSigned,
    trailingWidget: isSigned
        ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary, size: 18)
        : null,
    onTap: isSigned ? null : () => onSign(signer),
  );

  static String _deviceIconPath(HardwareWalletType type) => switch (type) {
    HardwareWalletType.ledger => "assets/new-ui/hardware_wallets/device_ledger_nano_x.svg",
    HardwareWalletType.bitbox => "assets/new-ui/hardware_wallets/device_bitbox.svg",
    HardwareWalletType.trezor => "assets/new-ui/hardware_wallets/device_trezor_safe_7.svg",
    _ => "assets/new-ui/hardware_wallet.svg",
  };
}

class _Header extends StatelessWidget {
  const _Header({required this.threshold, required this.signerCount});

  final int threshold;
  final int signerCount;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 6,
    children: [
      Text(
        "$threshold of $signerCount signatures needed",
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: 14,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      Text(
        "Select device to proceed with the signature",
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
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
