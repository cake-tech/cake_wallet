import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";

class _TestBalance extends Balance {
  _TestBalance({
    required Money available,
    Money? secondAvailable,
  }) : super(
          available,
          Money.zero(CryptoCurrency.btc),
          secondAvailable: secondAvailable,
        );
}

/// One BTC is worth 100 of [fiatCurrency], so 12.3456 BTC is 1,234.56.
BalanceRecord _record({
  required String available,
  String? secondAvailable,
  FiatCurrency? fiatCurrency = FiatCurrency.usd,
  String? languageCode,
}) =>
    BalanceRecord(
      raw: _TestBalance(
        available: Money.parse(available, CryptoCurrency.btc),
        secondAvailable:
            secondAvailable == null ? null : Money.parse(secondAvailable, CryptoCurrency.btc),
      ),
      exchangeRate: fiatCurrency == null
          ? null
          : ExchangeRate.fromAmounts(
              Money.parse("1", CryptoCurrency.btc),
              Money.parse("100", fiatCurrency),
            ),
      asset: CryptoCurrency.btc,
      secondAsset: CryptoCurrency.btc,
      fiatCurrency: fiatCurrency,
    );

void main() {
  group("BalanceRecord fiat balances", () {
    test("convert the crypto balances into fiat", () {
      final record = _record(available: "12.3456", secondAvailable: "0.0701");

      expect(record.fiatAvailableBalanceRaw, Money.parse("1234.56", FiatCurrency.usd));
      expect(record.fiatSecondAvailableBalanceRaw, Money.parse("7.01", FiatCurrency.usd));
    });

    test("add the second balance into the combined total", () {
      final record = _record(available: "10.005", secondAvailable: "2.3406");

      expect(record.combinedFiatAvailableBalance, Money.parse("1234.56", FiatCurrency.usd));
    });

    test("count a missing second balance as zero in the combined total", () {
      final record = _record(available: "12.3456");

      expect(record.combinedFiatAvailableBalance, Money.parse("1234.56", FiatCurrency.usd));
    });

    test("are empty when fiat is turned off", () {
      final record = _record(available: "12.3456", fiatCurrency: null, languageCode: "en");

      expect(record.fiatAvailableBalanceRaw, isNull);
      expect(record.fiatAvailableBalanceRaw, isNull);
      expect(record.combinedFiatAvailableBalance, isNull);
    });
  });
}
