import "dart:io";

import "package:cake_wallet/bitcoin_cash/bitcoin_cash.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/utils/currency_from_serialized.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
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

void main() {
  group("currencyFromSerialized", () {
    test("round trips a currency with a dot in its title", () async {
      expect(CryptoCurrency.usdcEPoly.serialized, "crypto^USDC.E^POL");
      expect(
        await currencyFromSerialized(CryptoCurrency.usdcEPoly.serialized),
        CryptoCurrency.usdcEPoly,
      );
    });

    test("round trips native and tagged currencies", () async {
      for (final currency in [
        CryptoCurrency.btc,
        CryptoCurrency.xmr,
        CryptoCurrency.usdterc20,
        CryptoCurrency.usdtOmni,
      ]) {
        expect(await currencyFromSerialized(currency.serialized), currency);
      }
    });

    test("round trips the default CashTokens", () async {
      final root = Directory.systemTemp.createTempSync("currency_from_serialized_");
      PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
      Directory("${root.path}/cake_wallet").createSync(recursive: true);
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await initDb();
      addTearDown(() => db?.close());

      final tokens = bitcoinCash!.getDefaultTokens();
      expect(tokens.map((token) => token.title), ["MUSD", "PUSD"]);
      for (final token in tokens) {
        expect(await currencyFromSerialized(token.serialized), token);
      }
    });

    test("round trips fiat", () async {
      expect(await currencyFromSerialized(FiatCurrency.usd.serialized), FiatCurrency.usd);
    });

    test("still reads the old dot separated format", () async {
      expect(await currencyFromSerialized("crypto.BTC"), CryptoCurrency.btc);
      expect(await currencyFromSerialized("crypto.USDT.ETH"), CryptoCurrency.usdterc20);
      expect(await currencyFromSerialized("fiat.USD"), FiatCurrency.usd);
    });
  });

  group("moneyFromSerialized", () {
    test("round trips", () async {
      final money = Money.parse("12.5", CryptoCurrency.usdcEPoly);

      final parsed = await moneyFromSerialized(money.serialized);

      expect(parsed.currency, CryptoCurrency.usdcEPoly);
      expect(parsed.amount, money.amount);
    });

    test("still reads the old dot separated format", () async {
      final parsed = await moneyFromSerialized("crypto.BTC:150000000");

      expect(parsed.currency, CryptoCurrency.btc);
      expect(parsed.amount, BigInt.from(150000000));
    });
  });
}
