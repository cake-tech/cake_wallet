import "package:cake_wallet/entities/hardware_wallet/hardware_wallet_device.dart";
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
    if (hardwareWalletType == null && !isMultiSigWallet) {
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
                imageUrl: hardwareWalletType?.hardwareWalletIcon,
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
}
