import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter/material.dart";

class WalletInfoBar extends StatelessWidget {
  const WalletInfoBar({
    required this.name,
    required this.hardwareWalletType,
    required this.isMultiSigWallet,
    super.key,
  });

  final String name;
  final HardwareWalletType? hardwareWalletType;
  final bool isMultiSigWallet;

  @override
  Widget build(BuildContext context) {
    final semanticsLabel = hardwareWalletType == null
        ? name
        : "$name, ${S.of(context).hardware_wallet}";

    return Semantics(
      identifier: "home_page_wallet_name_text_key",
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              transitionBuilder: (child, animation) => SizeTransition(
                axis: Axis.horizontal,
                sizeFactor: animation,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: _WalletTypeIcon(
                isMultiSigWallet: isMultiSigWallet,
                hardwareWalletType: hardwareWalletType,
              ),
            ),
            Expanded(
              child: Text(
                name,
                key: const ValueKey("home_page_wallet_name_text_key"),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: Theme.of(context).colorScheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletTypeIcon extends StatelessWidget {
  const _WalletTypeIcon({
    required this.isMultiSigWallet,
    required this.hardwareWalletType,
  });

  final HardwareWalletType? hardwareWalletType;
  final bool isMultiSigWallet;

  @override
  Widget build(BuildContext context) {
    if (hardwareWalletIcon == null && !isMultiSigWallet) {
      return const SizedBox.shrink(key: ValueKey("empty"));
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: isMultiSigWallet
            ? Icon(
                Icons.group_work_outlined,
                key: const ValueKey("multisig_wallet_icon"),
                size: 24,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              )
            : CakeImageWidget(
                imageUrl: hardwareWalletIcon,
                key: const ValueKey("hardware_wallet_icon"),
                width: 24,
                height: 24,
                colorFilter: ColorFilter.mode(
                  Theme.of(context).colorScheme.onSurfaceVariant,
                  BlendMode.srcIn,
                ),
              ),
      ),
    );
  }

  String? get hardwareWalletIcon {
    switch (hardwareWalletType) {
      case null:
        return null;
      case HardwareWalletType.bitbox:
        return "assets/new-ui/hardware_wallets/device_bitbox.svg";
      case HardwareWalletType.ledger:
        return "assets/new-ui/hardware_wallets/device_ledger_nano_x.svg";
      case HardwareWalletType.trezor:
        return "assets/new-ui/hardware_wallets/device_trezor_safe_5.svg";
      case HardwareWalletType.cupcake:
        return "assets/images/cupcake.svg";
      case HardwareWalletType.coldcard:
      case HardwareWalletType.seedsigner:
      case HardwareWalletType.keystone:
        return "assets/images/hardware_wallet/device_qr.svg";
    }
  }
}
