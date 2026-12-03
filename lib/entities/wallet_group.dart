import "package:cake_wallet/new-ui/entries/omnichain_wallet/wallet_icon.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";

class WalletGroup {
  WalletGroup(
      this.groupKey, {
        List<WalletInfo> wallets = const [],
        this.groupName,
        this.icon,
        this.canManageNetworks = false,
      }) : wallets = List.unmodifiable(wallets);

  /// Primary identifier for the group: the wallets' `groupId` (the `walletGroup` row id).
  final String groupKey;
  final List<WalletInfo> wallets;
  final String? groupName;
  final WalletIcon? icon;

  final bool canManageNetworks;

  int get activeWalletCount => wallets.where((w) => w.isReady).length;

  int get placeholderCount => wallets.length - activeWalletCount;

  bool get isSingleNetwork => activeWalletCount + placeholderCount == 1;

  WalletIcon get displayIcon {
    if (isSingleNetwork) {
      return WalletIcon(
        type: .crypto,
        value: wallets.single.type.name,
        colorIndex: 0,
        backgroundEnabled: false,
      );
    }
    final icon = this.icon;
    return icon != null && _isCustomIcon(icon) ? icon : WalletIcon.defaultIcon;
  }

  static bool _isCustomIcon(WalletIcon icon) => switch (icon.type) {
    .emoji => icon.value.isNotEmpty,
    .image => icon.value.isNotEmpty && !_isCurrencyIconPath(icon.value),
    .crypto || .preset => false,
  };

  static bool _isCurrencyIconPath(String path) => WalletType.values.any(
    (type) => type != .none && getCryptoCurrencyIconForWalletListItem(type) == path,
  );

  WalletGroup copyWith({
    List<WalletInfo>? wallets,
    String? groupName,
    WalletIcon? icon,
    bool? canManageNetworks,
  }) =>
      WalletGroup(
        groupKey,
        wallets: wallets ?? this.wallets,
        groupName: groupName ?? this.groupName,
        icon: icon ?? this.icon,
        canManageNetworks: canManageNetworks ?? this.canManageNetworks,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is WalletGroup &&
              other.groupKey == groupKey &&
              other.groupName == groupName &&
              other.icon == icon &&
              other.canManageNetworks == canManageNetworks &&
              _sameWallets(other.wallets, wallets);

  @override
  int get hashCode => Object.hash(groupKey, groupName, icon, canManageNetworks,
      Object.hashAll(wallets.map((w) => w.id)));

  static bool _sameWallets(List<WalletInfo> a, List<WalletInfo> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }
}
