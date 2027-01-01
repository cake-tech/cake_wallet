import "dart:io";

import "package:cake_wallet/bitcoin_cash/bitcoin_cash.dart";
import "package:cw_bitcoin/bitcoin_mnemonics_bip39.dart";
import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  test("a token that the user adds is on the balance list", () async {
    final root = Directory.systemTemp.createTempSync("bitcoin_cash_add_token_");
    SharedPreferences.setMockInitialValues({});
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory("${root.path}/cake_wallet").createSync(recursive: true);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initDb();
    addTearDown(() => db?.close());

    const seed =
        "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon "
        "abandon about";
    final wallet = BitcoinCashWallet(
      mnemonic: seed,
      password: "",
      walletInfo: WalletInfo.external(
        id: "bitcoinCash_add_token",
        name: "add_token",
        type: WalletType.bitcoinCash,
        isRecovery: false,
        restoreHeight: 0,
        date: DateTime(2026),
        dirPath: "",
        path: "",
        address: "",
      ),
      derivationInfo: DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: "m/44'/145'/0'",
      ),
      encryptionFileUtils: encryptionFileUtilsFor(false),
      seedBytes: MnemonicBip39.toSeed(seed),
    );

    // What the page to add a token hands over. It does not set enabled, which is off by default.
    final fromPage = CryptoCurrency(name: "Test Dollar", title: "TESTD", decimals: 2);
    final category = "ab" * 32;
    await bitcoinCash!.addToken(wallet, fromPage, category);

    final token = bitcoinCash!.getToken(wallet, category)!;
    expect(token.enabled, isTrue);
    expect(wallet.balance[token]!.available.isZero, isTrue);

    // Switched off by the user, it stays off
    token.enabled = false;
    await bitcoinCash!.addToken(wallet, token, category);
    expect(bitcoinCash!.getToken(wallet, category)!.enabled, isFalse);
    expect(wallet.balance.containsKey(token), isFalse);
  });
}
