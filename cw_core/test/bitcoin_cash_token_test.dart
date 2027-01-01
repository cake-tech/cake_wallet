import "dart:io";

import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/root_dir.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

BitcoinCashToken _token({
  String category = "ab",
  String symbol = "TUSD",
  String? walletName,
  bool enabled = true,
}) => BitcoinCashToken(
  name: "Test USD",
  symbol: symbol,
  category: category * 32,
  decimal: 2,
  enabled: enabled,
  walletName: walletName,
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    final root = Directory.systemTemp.createTempSync("cw_bitcoin_cash_token_");
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory("${root.path}/cake_wallet").createSync(recursive: true);
  });

  tearDownAll(() => db?.close());

  group("identity", () {
    test("is the category, whatever the symbol says", () {
      expect(_token(symbol: "MUSD"), _token(symbol: "OTHER"));
      expect(_token(symbol: "MUSD"), isNot(_token(symbol: "MUSD", category: "cd")));
      expect(_token(category: "AB"), _token());
      expect(_token().hashCode, _token(symbol: "OTHER").hashCode);
    });

    test("is never the coin of the chain", () {
      expect(_token(symbol: "BCH"), isNot(CryptoCurrency.bch));
      expect(_token(symbol: "BCH").isSameAsset(CryptoCurrency.bch), isFalse);
    });

    test("needs a category of 64 hex digits", () {
      expect(BitcoinCashToken.isValidCategory("ab" * 32), isTrue);
      expect(BitcoinCashToken.isValidCategory("AB" * 32), isTrue);
      expect(BitcoinCashToken.isValidCategory("${"ab" * 31}a"), isFalse);
      expect(BitcoinCashToken.isValidCategory("${"ab" * 32}a"), isFalse);
      expect(BitcoinCashToken.isValidCategory("${"ab" * 31}xy"), isFalse);
      expect(BitcoinCashToken.isValidCategory(""), isFalse);
    });
  });

  group("table", () {
    test("is added to a version 18 database", () async {
      final version18 = await databaseFactoryFfi.openDatabase(
        "${(await getAppDir()).path}/cake.db",
        options: OpenDatabaseOptions(version: 18, onCreate: (db, _) async {}),
      );
      await version18.close();

      await initDb();

      await _token(walletName: "wallet").save();
      expect(await BitcoinCashToken.getAllForWallet("wallet"), [_token()]);
    });

    test("keeps every field", () async {
      await initDb();
      await BitcoinCashToken(
        name: "Test USD",
        symbol: "TUSD",
        category: "ab" * 32,
        decimal: 2,
        enabled: false,
        iconPath: "icon",
        isPotentialScam: true,
        walletName: "wallet",
      ).save();

      final token = (await BitcoinCashToken.getAllForWallet("wallet")).single;
      expect(token.name, "Test USD");
      expect(token.symbol, "TUSD");
      expect(token.title, "TUSD");
      expect(token.decimals, 2);
      expect(token.enabled, isFalse);
      expect(token.iconPath, "icon");
      expect(token.isPotentialScam, isTrue);
      expect(token.tag, "BCH");
    });

    test("holds a token once per wallet", () async {
      await initDb();
      await _token(walletName: "first").save();
      await _token(walletName: "first", category: "AB", enabled: false).save();
      await _token(walletName: "second").save();

      final first = await BitcoinCashToken.getAllForWallet("first");
      expect(first.single.enabled, isFalse);
      expect((await BitcoinCashToken.getAllForWallet("second")).single.enabled, isTrue);
    });

    test("follows a wallet that is renamed or deleted", () async {
      await initDb();
      await _token(walletName: "old").save();
      await _token(walletName: "other").save();

      await BitcoinCashToken.renameWallet("old", "new");
      expect(await BitcoinCashToken.getAllForWallet("old"), isEmpty);
      expect(await BitcoinCashToken.getAllForWallet("new"), hasLength(1));

      await BitcoinCashToken.deleteAllForWallet("new");
      expect(await BitcoinCashToken.getAllForWallet("new"), isEmpty);
      expect(await BitcoinCashToken.getAllForWallet("other"), hasLength(1));
    });
  });
}
