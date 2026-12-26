import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";

String ltr(String amount) => "\u2066$amount\u2069";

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
  bool showFiatIsoCode = false,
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
      availableBalance: available,
      secondAvailableBalance: secondAvailable ?? "",
      asset: CryptoCurrency.btc,
      secondAsset: CryptoCurrency.btc,
      fiatCurrency: fiatCurrency,
      showFiatIsoCode: showFiatIsoCode,
      formattedAssetTitle: "BTC",
      languageCode: languageCode,
    );

void main() {
  group("BalanceRecord fiat balances", () {
    test("convert the crypto balances into fiat", () {
      final record = _record(available: "12.3456", secondAvailable: "0.0701");

      expect(record.fiatAvailableBalanceRaw, Money.parse("1234.56", FiatCurrency.usd));
      expect(record.fiatSecondAvailableBalanceRaw, Money.parse("7.01", FiatCurrency.usd));
    });

    test("carry the currency sign in front of the amount", () {
      final record = _record(
        available: "12.3456",
        secondAvailable: "0.0701",
        languageCode: "en",
      );

      expect(record.fiatAvailableBalance, ltr(r"$1,234.56"));
      expect(record.fiatSecondAvailableBalance, ltr(r"$7.01"));
    });

    test("carry the currency code in front when the format is ISO codes", () {
      final record = _record(
        available: "10.005",
        secondAvailable: "2.3406",
        showFiatIsoCode: true,
        languageCode: "en",
      );

      expect(record.fiatAvailableBalance, ltr("USD 1,000.50"));
      expect(record.fiatSecondAvailableBalance, ltr("USD 234.06"));
    });

    test("use the app language's separators for the amount", () {
      expect(
        _record(available: "12.3456", languageCode: "de").fiatAvailableBalance,
        ltr(r"$1.234,56"),
      );
      expect(
        _record(available: "12.3456", fiatCurrency: FiatCurrency.sek, languageCode: "de")
            .fiatAvailableBalance,
        ltr("1.234,56 kr"),
      );
    });

    test("keep two decimals for whole amounts", () {
      expect(_record(available: "1", languageCode: "en").fiatAvailableBalance, ltr(r"$100.00"));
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
      expect(record.fiatAvailableBalance, "");
      expect(record.combinedFiatAvailableBalance, isNull);
    });
  });
}
