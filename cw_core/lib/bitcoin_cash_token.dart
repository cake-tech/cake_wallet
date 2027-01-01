import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:sqflite/sqflite.dart";

/// A fungible CashToken on Bitcoin Cash, identified by its 32-byte category
class BitcoinCashToken extends CryptoCurrency {
  BitcoinCashToken({
    required this.name,
    required this.symbol,
    required String category,
    required this.decimal,
    bool enabled = true,
    this.iconPath,
    this.tag = "BCH",
    this.isPotentialScam = false,
    super.groups,
    this.id = 0,
    this.walletName,
  }) : category = category.toLowerCase(),
       _enabled = enabled,
       super(
         name: symbol.toLowerCase(),
         title: symbol.toUpperCase(),
         fullName: name,
         tag: tag,
         iconPath: iconPath,
         decimals: decimal,
         isPotentialScam: isPotentialScam,
       );

  BitcoinCashToken.copyWith(
    BitcoinCashToken other, {
    String? icon,
    bool? enabled,
    String? walletName,
  }) : this(
         name: other.name,
         symbol: other.symbol,
         category: other.category,
         decimal: other.decimal,
         enabled: enabled ?? other.enabled,
         iconPath: icon ?? other.iconPath,
         tag: other.tag,
         isPotentialScam: other.isPotentialScam,
         groups: other.groups,
         walletName: walletName ?? other.walletName,
       );

  BitcoinCashToken.fromMap(Map<String, Object?> map)
    : this(
        name: map["name"] as String? ?? "",
        symbol: map["symbol"] as String? ?? "",
        category: map["category"] as String? ?? "",
        decimal: (map["decimal"] ?? 0) as int,
        enabled: _getBoolFromDB(map["enabled"], defaultValue: true),
        iconPath: map["iconPath"] as String?,
        tag: map["tag"] as String? ?? "BCH",
        isPotentialScam: _getBoolFromDB(map["isPotentialScam"]),
        id: (map[selfIdColumn] ?? 0) as int,
        walletName: map["walletName"] as String?,
      );

  @override
  final String name;

  @override
  final String symbol;

  final String category;

  final int decimal;

  bool _enabled;

  @override
  final String? iconPath;

  @override
  final String? tag;

  @override
  bool isPotentialScam;

  int id;
  String? walletName;

  @override
  bool get enabled => _enabled;

  @override
  set enabled(bool value) => _enabled = value;

  static final _categoryPattern = RegExp(r"^[0-9a-fA-F]{64}$");

  static bool isValidCategory(String value) => _categoryPattern.hasMatch(value);

  static bool _getBoolFromDB(value, {bool? defaultValue}) {
    if (value is bool) {
      return value;
    } else if (value is int) {
      return value == 1;
    } else {
      return defaultValue ?? false;
    }
  }

  Map<String, dynamic> toMap() => {
    selfIdColumn: id,
    "walletName": walletName,
    "name": name,
    "symbol": symbol,
    "category": category,
    "decimal": decimal,
    "enabled": _enabled ? 1 : 0,
    "iconPath": iconPath,
    "tag": tag,
    "isPotentialScam": isPotentialScam ? 1 : 0,
  };

  static String get tableName => "BitcoinCashToken";
  static String get selfIdColumn => "${tableName}Id";

  Future<int> save() async {
    if (walletName == null) {
      throw StateError("BitcoinCashToken.save() requires walletName to be set");
    }

    final json = toMap();
    if (json[selfIdColumn] == 0) {
      json[selfIdColumn] = null;
    }
    id = await db!.insert(tableName, json, conflictAlgorithm: ConflictAlgorithm.replace);
    return id;
  }

  static Future<List<BitcoinCashToken>> selectList(
    String where,
    List<dynamic> whereArgs, {
    String? orderBy,
  }) async {
    orderBy ??= selfIdColumn;
    final list = await db!.query(
      tableName,
      where: where.isNotEmpty ? where : "1 = 1",
      whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
      orderBy: orderBy,
    );
    return List.generate(list.length, (index) => BitcoinCashToken.fromMap(list[index]));
  }

  static Future<List<BitcoinCashToken>> getAllForWallet(String walletName) async =>
      selectList("walletName = ?", [walletName]);

  static Future<int> deleteForWallet(String walletName, String category) => db!.delete(
    tableName,
    where: "walletName = ? AND category = ?",
    whereArgs: [walletName, category],
  );

  static Future<int> deleteAllForWallet(String walletName) =>
      db!.delete(tableName, where: "walletName = ?", whereArgs: [walletName]);

  static Future<void> renameWallet(String oldName, String newName) async {
    await db!.delete(tableName, where: "walletName = ?", whereArgs: [newName]);
    await db!.update(
      tableName,
      {"walletName": newName},
      where: "walletName = ?",
      whereArgs: [oldName],
    );
  }

  @override
  bool isSameAsset(CryptoCurrency walletCurrency) =>
      walletCurrency is BitcoinCashToken && walletCurrency.category == category;

  // Anyone can create a token with any symbol, so only the category tells two tokens apart
  @override
  bool operator ==(other) => other is BitcoinCashToken && other.category == category;

  @override
  int get hashCode => category.hashCode;

  @override
  String get apiString => "bch.$category";

  @override
  String get serialized => "bch^$category";
}
