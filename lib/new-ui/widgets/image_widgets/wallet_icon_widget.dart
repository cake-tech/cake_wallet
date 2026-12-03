import "package:cake_wallet/new-ui/entries/omnichain_wallet/wallet_icon.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/wallet_preset_icons.dart";
import "package:cake_wallet/new-ui/pages/omnichain_wallet/omnichain_wallet_emoji_picker_sheet.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";

class WalletIconAvatar extends StatelessWidget {
  const WalletIconAvatar({
    required this.icon,
    this.size = 100,
    this.contentSize = 48,
    this.iconColor,
    this.solidDefault = true,
    super.key,
  });

  final WalletIcon? icon;
  final double size;
  final double contentSize;
  final Color? iconColor;
  final bool solidDefault;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = this.icon;

    final isDefault =
        icon == null || (icon.type == .preset && icon.value == WalletPresetIcons.defaultValue);
    final solid = solidDefault && isDefault;

    final colors = OmniChainWalletEmojiPickerSheet.backgroundColors(context);
    final colorIndex = (icon?.colorIndex ?? 0).clamp(0, colors.length - 1);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: .circle,
        color: solid ? scheme.onSurface : null,
        gradient: !solid && (icon?.backgroundEnabled ?? true) ? colors[colorIndex] : null,
      ),
      alignment: .center,
      child: WalletIconContent(
        icon: icon,
        size: contentSize,
        iconColor: iconColor ?? (solid ? scheme.surface : null),
      ),
    );
  }
}

class WalletIconContent extends StatelessWidget {
  const WalletIconContent({required this.icon, required this.size, this.iconColor, super.key});

  final WalletIcon? icon;
  final double size;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    if (icon == null || icon.value.isEmpty) return const SizedBox.shrink();

    switch (icon.type) {
      case WalletIconType.emoji:
        return Text(icon.value, style: TextStyle(fontSize: size * 0.85, height: 1));
      case WalletIconType.image:
        return CakeImageWidget(imageUrl: icon.value, width: size, height: size);
      case WalletIconType.preset:
        final assetPath = WalletPresetIcons.assetPathFor(icon.value) ?? icon.value;
        return CakeImageWidget(
          imageUrl: assetPath,
          width: size,
          height: size,
          color: iconColor ?? Theme.of(context).colorScheme.onPrimaryContainer,
        );
      case WalletIconType.crypto:
        final walletType = WalletType.values.asNameMap()[icon.value];
        final assetPath = walletType != null
            ? getCryptoCurrencyIconForWalletListItem(walletType)
            : icon.value;
        return CakeImageWidget(imageUrl: assetPath, width: size, height: size);
    }
  }
}
