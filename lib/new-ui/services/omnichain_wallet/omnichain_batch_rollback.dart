import "dart:io";

import "package:cake_wallet/core/key_service.dart";
import "package:cake_wallet/entities/preferences_key.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/omnichain_creation_record.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/pathForWallet.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_group_db_entry.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:shared_preferences/shared_preferences.dart";

Future<void> rollbackOmniChainBatch(
  OmniChainCreationRecord record, {
  required KeyService keyService,
  Map<String, WalletBase> openWallets = const {},
}) async {
  for (final entry in record.wallets.reversed) {
    final opened = openWallets[entry.id];
    if (opened != null) {
      await _guard("close ${entry.id}", () => opened.close(shouldCleanup: true));
    }

    final stored = await WalletInfo.getById(entry.id);
    final info = stored ??
        WalletInfo.external(
          id: entry.id,
          name: "",
          type: entry.type,
          isRecovery: false,
          restoreHeight: 0,
          date: DateTime.now(),
          dirPath: "",
          path: "",
          address: "",
        );

    await _guard("delete files of ${entry.id}", () async {
      final dir = Directory(await walletDirPathOf(info));
      if (dir.existsSync()) await dir.delete(recursive: true);
    });

    if (stored != null) {
      await _guard("delete WalletInfo of ${entry.id}", () => _deleteWalletInfo(stored));
    }

    await _guard(
      "delete password of ${entry.id}",
      () => keyService.deleteWalletPasswordForWallet(info),
    );
  }

  if (record.isNewGroup) {
    await _guard("delete group ${record.groupId}", () => WalletGroupDbEntry.delete(record.groupId));
  }
}

Future<void> recoverInterruptedOmniChainBatch({
  required SharedPreferences preferences,
  required KeyService keyService,
}) async {
  final record = OmniChainCreationRecord.load(preferences);
  if (record != null) {
    printV("Recovering an interrupted wallet creation of ${record.wallets.length} wallets");
    final toRollback = record.isPrimaryCreated ? record.onlyWith(.creating) : record;
    await rollbackOmniChainBatch(toRollback, keyService: keyService);

    final currentName = preferences.getString(PreferencesKey.currentWalletName);
    if (!record.isPrimaryCreated && (currentName?.endsWith("(${record.groupId})") ?? false)) {
      final remaining = await WalletInfo.getAll();
      if (remaining.isEmpty) {
        await preferences.remove(PreferencesKey.currentWalletName);
      } else {
        final fallback = remaining.first;
        await preferences.setString(PreferencesKey.currentWalletName, fallback.name);
        await preferences.setInt(PreferencesKey.currentWalletType, serializeToInt(fallback.type));
      }
    }
  }
}

Future<void> _deleteWalletInfo(WalletInfo info) async {
  final internalId = info.internalId;
  await WalletInfoAddressInfo.deleteByWalletInfoId(internalId);
  await WalletInfoAddressMap.deleteByWalletInfoId(internalId);
  for (final type in WalletInfoAddressType.values) {
    await WalletInfoAddress.deleteByType(internalId, type);
  }
  await WalletInfoAccount.deleteByWalletInfoId(internalId);
  await db!.delete(
    DerivationInfo.tableName,
    where: "${DerivationInfo.selfIdColumn} = ?",
    whereArgs: [info.derivationInfoId],
  );
  await WalletInfo.delete(info);
}

Future<void> _guard(String step, Future<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    printV("OmniChain rollback: failed to $step: $e");
  }
}

