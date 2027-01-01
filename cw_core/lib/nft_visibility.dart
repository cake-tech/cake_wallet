import "package:cw_core/db/sqlite.dart";
import "package:sqflite/sqflite.dart";

class NFTVisibility {
  NFTVisibility({
    required this.walletName,
    required this.chain,
    required this.identifier,
    required this.hidden,
  });

  NFTVisibility.copyWith(NFTVisibility other, {required this.walletName})
      : chain = other.chain,
        identifier = other.identifier,
        hidden = other.hidden;

  factory NFTVisibility.fromMap(Map<String, Object?> map) => NFTVisibility(
        walletName: map["walletName"]! as String,
        chain: map["chain"]! as String,
        identifier: map["identifier"]! as String,
        hidden: map["hidden"] == 1,
      );

  final String walletName;
  final String chain;
  final String identifier;
  final bool hidden;

  static String get tableName => "NFTVisibility";

  Map<String, Object?> toMap() => {
        "walletName": walletName,
        "chain": chain,
        "identifier": identifier,
        "hidden": hidden ? 1 : 0,
      };

  Future<int> save() =>
      db!.insert(tableName, toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<List<NFTVisibility>> getAllForWallet(String walletName, [String? chain]) async {
    final rows = await db!.query(
      tableName,
      where: chain == null ? "walletName = ?" : "walletName = ? AND chain = ?",
      whereArgs: chain == null ? [walletName] : [walletName, chain],
    );

    return rows.map(NFTVisibility.fromMap).toList();
  }

  static Future<int> deleteOne(String walletName, String chain, String identifier) => db!.delete(
        tableName,
        where: "walletName = ? AND chain = ? AND identifier = ?",
        whereArgs: [walletName, chain, identifier],
      );

  static String _scope(List<String>? chains) =>
      chains == null ? "" : " AND chain IN (${List.filled(chains.length, "?").join(", ")})";

  static Future<int> deleteAllForWallet(String walletName, {List<String>? chains}) async {
    if (chains != null && chains.isEmpty) {
      return 0;
    }

    return db!.delete(
      tableName,
      where: "walletName = ?${_scope(chains)}",
      whereArgs: [walletName, ...?chains],
    );
  }

  static Future<void> renameWallet(
    String oldName,
    String newName, {
    List<String>? chains,
  }) async {
    if (chains != null && chains.isEmpty) {
      return;
    }

    await db!.delete(
      tableName,
      where: "walletName = ?${_scope(chains)}",
      whereArgs: [newName, ...?chains],
    );
    await db!.update(
      tableName,
      {"walletName": newName},
      where: "walletName = ?${_scope(chains)}",
      whereArgs: [oldName, ...?chains],
    );
  }
}
