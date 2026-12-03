import "dart:async";

import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/wallet_display_name.dart";
import "package:cake_wallet/entities/wallet_group.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/wallet_icon.dart";
import "package:cake_wallet/new-ui/utils/omnichain_compatibility.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_group_db_entry.dart";
import "package:cw_core/wallet_info.dart";
import "package:rxdart/rxdart.dart";

class WalletGroupService {
  final _subject = BehaviorSubject<List<WalletGroup>>.seeded(const []);

  Future<void> _lastUpdate = Future.value();

  List<WalletGroup> get groups => _subject.value;

  Stream<List<WalletGroup>> watch() => _subject.stream;

  Future<List<WalletGroup>> getAllGroups() async => [
    for (final g in await WalletGroupDbEntry.getAll())
      WalletGroup(g.id, groupName: g.name, icon: _iconFromPersisted(g)),
  ];

  Future<bool> isGroupNameTaken(String name, {String? excludeGroupKey}) =>
      WalletGroupDbEntry.nameExists(name.trim(), excludeId: excludeGroupKey);

  Future<bool> groupNameExists(String name) => isGroupNameTaken(name);

  String resolveGroupKey(WalletInfo walletInfo) {
    final groupId = walletInfo.groupId;
    if (groupId != null && groupId.isNotEmpty) return groupId;
    return walletInfo.id;
  }

  List<WalletInfo> getWalletsInGroup(String groupKey) => _find(groupKey)?.wallets ?? const [];

  WalletGroup? getGroup(String groupKey) => _find(groupKey);

  String? getGroupName(WalletInfo walletInfo) => _persistedGroupOf(walletInfo)?.groupName;

  WalletIcon? getGroupIcon(WalletInfo walletInfo) => _persistedGroupOf(walletInfo)?.displayIcon;

  bool canManageNetworks(WalletInfo walletInfo) =>
      _find(resolveGroupKey(walletInfo))?.canManageNetworks ?? false;

  Stream<bool> watchCanManageNetworks(WalletInfo walletInfo) =>
      watch().map((_) => canManageNetworks(walletInfo)).distinct();

  Future<void> createWalletGroup(String groupId, {String? name, WalletIcon? icon}) async {
    await WalletGroupDbEntry.external(
      id: groupId,
      name: name?.trim(),
      iconType: icon?.type.name,
      iconValue: icon?.value,
      iconColor: icon?.colorIndex.toString(),
      iconBg: icon?.backgroundEnabled.toString(),
    ).save();
    if (name != null) await getIt.get<WalletDisplayNames>().refresh();
  }

  Future<void> setGroupIdForWalletInfo(WalletInfo walletInfo, String groupId) async {
    walletInfo.groupId = groupId;
    await walletInfo.save();
  }

  Future<void> setGroupName(String groupKey, String name) async {
    final trimmed = name.trim();
    if (groupKey.isEmpty || trimmed.isEmpty) {
      throw ArgumentError("setGroupName: empty groupKey or name");
    }

    final updated = await WalletGroupDbEntry.updateName(groupKey, trimmed);
    if (updated == 0) {
      throw Exception("setGroupName: no group row for id $groupKey");
    }

    _replaceGroup(groupKey, (g) => g.copyWith(groupName: trimmed));
    await getIt.get<WalletDisplayNames>().refresh();
  }

  Future<void> setGroupIcon(String groupKey, WalletIcon icon) async {
    if (groupKey.isEmpty) throw ArgumentError("setGroupIcon: empty groupKey");

    final updated = await WalletGroupDbEntry.updateIcon(
      groupKey,
      iconType: icon.type.name,
      iconValue: icon.value,
      iconColor: icon.colorIndex.toString(),
      iconBg: icon.backgroundEnabled.toString(),
    );
    if (updated == 0) {
      throw Exception("setGroupIcon: no group row for id $groupKey");
    }

    _replaceGroup(groupKey, (g) => g.copyWith(icon: icon));
  }

  Future<void> setGroupIconForWallet(WalletInfo walletInfo, WalletIcon icon) async {
    final groupId = walletInfo.groupId;
    if (groupId == null || groupId.isEmpty) return;
    await setGroupIcon(groupId, icon);
  }

  Future<void> deleteGroupIfEmpty(String groupKey) async {
    final stillUsed = (await WalletInfo.getAll()).any((w) => w.groupId == groupKey);
    if (!stillUsed) {
      await WalletGroupDbEntry.delete(groupKey);
      await getIt.get<WalletDisplayNames>().refresh();
    }
  }
  
  Future<void> updateWalletGroups() async {
    final waitFor = _lastUpdate;
    final done = Completer<void>();
    _lastUpdate = done.future;

    await waitFor;

    try {
      final allWallets = await WalletInfo.getAll();
      final persisted = {for (final g in await WalletGroupDbEntry.getAll()) g.id: g};
      final built = _buildGroups(allWallets, persisted);
      _emit([
        for (final g in built)
          g.copyWith(canManageNetworks: await _computeCanManageNetworks(g.wallets)),
      ]);
    } finally {
      done.complete();
    }

    await getIt.get<WalletDisplayNames>().refresh();
  }

  void addWallet(WalletInfo walletInfo) {
    final key = resolveGroupKey(walletInfo);
    final existing = _find(key);

    if (existing == null) {
      _emit([
        ...groups,
        WalletGroup(key, wallets: [walletInfo]),
      ]);
      _scheduleCanManageNetworksRefresh(key);
      return;
    }
    if (existing.wallets.contains(walletInfo)) return;

    _replaceGroup(
      key,
      (g) => g.copyWith(wallets: [...g.wallets, walletInfo], canManageNetworks: false),
    );
    _scheduleCanManageNetworksRefresh(key);
  }

  void removeWallet(WalletInfo walletInfo) {
    final key = resolveGroupKey(walletInfo);
    final existing = _find(key);
    if (existing == null) return;

    final remaining = existing.wallets.where((w) => w.id != walletInfo.id).toList();
    if (remaining.isEmpty) {
      _emit(groups.where((g) => g.groupKey != key).toList());
    } else {
      _replaceGroup(key, (g) => g.copyWith(wallets: remaining, canManageNetworks: false));
      _scheduleCanManageNetworksRefresh(key);
    }
  }

  Future<bool> _computeCanManageNetworks(List<WalletInfo> wallets) async {
    try {
      return await isOmnichainCompatibleGroup(wallets);
    } catch (e) {
      printV("WalletGroupService: canManageNetworks check failed: $e");
      return false;
    }
  }

  void _scheduleCanManageNetworksRefresh(String groupKey) {
    final waitFor = _lastUpdate;
    final done = Completer<void>();
    _lastUpdate = done.future;

    unawaited(() async {
      try {
        await waitFor;
        final group = _find(groupKey);
        if (group == null) return;
        final walletIds = group.wallets.map((w) => w.id).toList();
        final canManage = await _computeCanManageNetworks(group.wallets);
        // Only apply if the wallets didn't change meanwhile (a newer refresh is queued then).
        _replaceGroup(
          groupKey,
          (g) => _sameIds(g.wallets, walletIds) ? g.copyWith(canManageNetworks: canManage) : g,
        );
      } finally {
        done.complete();
      }
    }());
  }

  static bool _sameIds(List<WalletInfo> wallets, List<String> ids) {
    if (wallets.length != ids.length) return false;
    for (var i = 0; i < ids.length; i++) {
      if (wallets[i].id != ids[i]) return false;
    }
    return true;
  }

  void _emit(List<WalletGroup> next) => _subject.add(List.unmodifiable(next));

  void _replaceGroup(String groupKey, WalletGroup Function(WalletGroup) change) {
    if (_find(groupKey) == null) return;
    _emit([for (final g in groups) g.groupKey == groupKey ? change(g) : g]);
  }

  WalletGroup? _find(String groupKey) {
    for (final g in groups) {
      if (g.groupKey == groupKey) return g;
    }
    return null;
  }

  WalletGroup? _persistedGroupOf(WalletInfo walletInfo) {
    final groupId = walletInfo.groupId;
    if (groupId == null || groupId.isEmpty) return null;
    return _find(groupId);
  }

  List<WalletGroup> _buildGroups(
    List<WalletInfo> allWallets,
    Map<String, WalletGroupDbEntry> persisted,
  ) {
    final byGroupId = <String, List<WalletInfo>>{};
    final ungrouped = <WalletInfo>[];

    for (final walletInfo in allWallets) {
      final groupId = walletInfo.groupId;
      if (groupId != null && groupId.isNotEmpty && persisted.containsKey(groupId)) {
        byGroupId.putIfAbsent(groupId, () => []).add(walletInfo);
      } else {
        ungrouped.add(walletInfo);
      }
    }

    return [
      for (final entry in byGroupId.entries)
        WalletGroup(
          entry.key,
          wallets: entry.value,
          groupName: persisted[entry.key]!.name,
          icon: _iconFromPersisted(persisted[entry.key]!),
        ),
      for (final walletInfo in ungrouped)
        WalletGroup(resolveGroupKey(walletInfo), wallets: [walletInfo]),
    ];
  }

  WalletIcon? _iconFromPersisted(WalletGroupDbEntry persisted) {
    final typeName = persisted.iconType;
    final value = persisted.iconValue;
    if (typeName == null || value == null) return null;

    final type = WalletIconType.values.asNameMap()[typeName];
    if (type == null) return null;

    final colorIndex = int.tryParse(persisted.iconColor ?? "") ?? 0;
    final backgroundEnabled = persisted.iconBg != "false";

    return WalletIcon(
      type: type,
      value: value,
      colorIndex: colorIndex,
      backgroundEnabled: backgroundEnabled,
    );
  }
}
