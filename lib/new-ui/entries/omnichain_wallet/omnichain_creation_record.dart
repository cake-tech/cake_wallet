import "dart:convert";

import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_type.dart";
import "package:shared_preferences/shared_preferences.dart";

enum OmniChainRecordStatus { queued, creating, created }

class OmniChainCreationRecordWallet {
  const OmniChainCreationRecordWallet({
    required this.id,
    required this.type,
    this.status = .queued,
  });

  factory OmniChainCreationRecordWallet.fromJson(Map<String, dynamic> json) =>
      OmniChainCreationRecordWallet(
        id: json["id"] as String,
        type: WalletType.values.byName(json["type"] as String),
        status: OmniChainRecordStatus.values.byName(json["status"] as String),
      );

  final String id;
  final WalletType type;
  final OmniChainRecordStatus status;

  OmniChainCreationRecordWallet withStatus(OmniChainRecordStatus status) =>
      OmniChainCreationRecordWallet(id: id, type: type, status: status);

  Map<String, dynamic> toJson() => {"id": id, "type": type.name, "status": status.name};
}

class OmniChainCreationRecord {
  const OmniChainCreationRecord({
    required this.groupId,
    required this.isNewGroup,
    required this.primaryId,
    required this.wallets,
  });

  factory OmniChainCreationRecord.fromJson(Map<String, dynamic> json) => OmniChainCreationRecord(
        groupId: json["groupId"] as String,
        isNewGroup: json["isNewGroup"] as bool,
        primaryId: json["primaryId"] as String,
        wallets: [
          for (final wallet in json["wallets"] as List<dynamic>)
            OmniChainCreationRecordWallet.fromJson(Map<String, dynamic>.from(wallet as Map)),
        ],
      );

  static const _preferencesKey = "omnichain_creation_record";

  final String groupId;
  final bool isNewGroup;
  final String primaryId;
  final List<OmniChainCreationRecordWallet> wallets;

  bool get isPrimaryCreated =>
      wallets.any((wallet) => wallet.id == primaryId && wallet.status == .created);

  OmniChainCreationRecord withStatus(String walletId, OmniChainRecordStatus status) =>
      OmniChainCreationRecord(
        groupId: groupId,
        isNewGroup: isNewGroup,
        primaryId: primaryId,
        wallets: [
          for (final wallet in wallets)
            wallet.id == walletId ? wallet.withStatus(status) : wallet,
        ],
      );

  OmniChainCreationRecord withWallet(OmniChainCreationRecordWallet entry) =>
      OmniChainCreationRecord(
        groupId: groupId,
        isNewGroup: isNewGroup,
        primaryId: primaryId,
        wallets: [...wallets, entry],
      );

  OmniChainCreationRecord withoutWallet(String walletId) => OmniChainCreationRecord(
        groupId: groupId,
        isNewGroup: isNewGroup,
        primaryId: primaryId,
        wallets: [for (final wallet in wallets) if (wallet.id != walletId) wallet],
      );

  OmniChainCreationRecord onlyWith(OmniChainRecordStatus status) => OmniChainCreationRecord(
        groupId: groupId,
        isNewGroup: false,
        primaryId: primaryId,
        wallets: [for (final wallet in wallets) if (wallet.status == status) wallet],
      );

  Map<String, dynamic> toJson() => {
        "groupId": groupId,
        "isNewGroup": isNewGroup,
        "primaryId": primaryId,
        "wallets": [for (final wallet in wallets) wallet.toJson()],
      };

  Future<void> save(SharedPreferences preferences) async {
    final saved = await preferences.setString(_preferencesKey, jsonEncode(toJson()));
    if (!saved) throw Exception("Failed to persist the wallet creation record");
  }

  static Future<void> clear(SharedPreferences preferences) => preferences.remove(_preferencesKey);

  static OmniChainCreationRecord? load(SharedPreferences preferences) {
    final raw = preferences.getString(_preferencesKey);
    if (raw == null) return null;

    try {
      return OmniChainCreationRecord.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (e) {
      printV("OmniChainCreationRecord: unreadable record: $e");
      return null;
    }
  }
}

