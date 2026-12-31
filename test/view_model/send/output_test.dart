import "package:cake_wallet/core/amount_parsing_proxy.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/send/output.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/sync_status.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" hide when;
import "package:mocktail/mocktail.dart";

typedef _Wallet = WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo>;

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock implements _Wallet {}

class _MockFiatConversionStore extends Mock implements FiatConversionStore {}

/// [Output] reacts to the wallet's sync status in its constructor. Handing it
/// something that is not [SyncedSyncStatus] keeps `calculateEstimatedFee` out of
/// the picture, so these tests only exercise the amount mirroring.
class _NotSynced extends SyncStatus {
  @override
  double progress() => 0;
}

void main() {
  setUpAll(() {
    // setCryptoAmount compares the input against the "all balance" label.
    S.current = const S();
  });

  final appStore = _MockAppStore();
  final settings = _MockSettingsStore();
  final wallet = _MockWallet();
  final fiatStore = _MockFiatConversionStore();

  setUp(() {
    reset(appStore);
    reset(settings);
    reset(wallet);
    reset(fiatStore);

    when(() => appStore.settingsStore).thenReturn(settings);
    when(() => wallet.type).thenReturn(WalletType.bitcoin);
    when(() => wallet.syncStatus).thenReturn(_NotSynced());
  });

  /// The [Money] that [Money.parse] turns [amount] into under the USD fiat
  /// currency, i.e. what the setters store for that fiat amount.
  Money usd(String amount) => Money.parse(amount, FiatCurrency.usd);

  /// Builds an output whose prices come from a fresh, per-test map. Tests add
  /// prices to it; anything absent simulates a currency the price feed missed.
  ({Output output, ObservableMap<CryptoCurrency, double> prices}) build(
    CryptoCurrency currency, {
    BitcoinAmountDisplayMode displayMode = BitcoinAmountDisplayMode.bitcoin,
    FiatCurrency fiatCurrency = FiatCurrency.usd,
  }) {
    final prices = ObservableMap<CryptoCurrency, double>();
    when(() => fiatStore.prices).thenReturn(prices);
    when(() => appStore.amountParsingProxy).thenReturn(AmountParsingProxy(displayMode));
    when(() => settings.fiatCurrency).thenReturn(fiatCurrency);

    return (output: Output(wallet, appStore, fiatStore, () => currency), prices: prices);
  }

  group("_updateFiatAmount via setCryptoAmount", () {
    test("converts the typed crypto amount to fiat", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");

      expect(output.fiatAmount, usd("33333.5"));
    });

    test("truncates fiat to the currency's decimals instead of rounding", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 33333.333;

      output.setCryptoAmount("0.5");

      // 0.5 * 33333.333 = 16666.6665, which ExchangeRate.convert truncates to
      // 16666.66 because USD has two decimals. Rounding would give 16666.67.
      expect(output.fiatAmount, usd("16666.66"));
      // Money equality aligns decimals, so this also pins the stored form that
      // displayFiatAmount prints.
      expect(output.fiatAmount!.toString(), "16666.66");
    });

    test("a missing price clears the fiat amount", () {
      final (:output, prices: _) = build(CryptoCurrency.btc);

      output.setCryptoAmount("0.5");

      expect(output.fiatAmount, isNull);
    });

    test("a zero, negative, NaN or infinite price shows zero fiat", () {
      for (final badPrice in [0.0, -1.0, double.nan, double.infinity, double.negativeInfinity]) {
        final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = badPrice;

        output.setCryptoAmount("0.5");

        // Settled behaviour for this direction: an unusable price clamps to
        // 0.0 inside fiatExchangeRate, so the fiat side shows zero rather than
        // clearing. The reverse direction clears the field instead; see the
        // crypto-side "clears the crypto amount" test.
        expect(output.fiatAmount, Money.zero(FiatCurrency.usd), reason: "price $badPrice");
      }
    });

    test("clearing the amount values zero rather than leaving the fiat stale", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");
      output.setCryptoAmount("");

      expect(output.cryptoAmount, isNull);
      expect(output.fiatAmount, Money.zero(FiatCurrency.usd));
    });

    test("an unparsable amount is treated as zero", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");

      // A null parse replaces the amount, and cryptoAmountMoney falls back to
      // zero for it.
      output.setCryptoAmount("not a number");

      expect(output.cryptoAmount, isNull);
      expect(output.fiatAmount, Money.zero(FiatCurrency.usd));
    });

    // The mirroring works on canonical amounts, so the display mode must not
    // change the result. Parameterized over both modes to prove that. Both
    // render Lightning in sats, so the typed input is in base units.
    for (final displayMode in [
      BitcoinAmountDisplayMode.satoshi,
      BitcoinAmountDisplayMode.satoshiForLightning,
    ]) {
      const lightningAmount = "50000000"; // 0.5 BTC in sats

      test("Lightning uses the BTC price ($displayMode)", () {
        final (:output, :prices) = build(CryptoCurrency.btcln, displayMode: displayMode)
          ..prices[CryptoCurrency.btc] = 66667;

        output.setCryptoAmount(lightningAmount);

        expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btcln));
        expect(output.fiatAmount, usd("33333.5"));
      });

      test("Lightning converts using the BTC price while keeping its own currency ($displayMode)",
          () {
        final (:output, :prices) = build(CryptoCurrency.btcln, displayMode: displayMode)
          ..prices[CryptoCurrency.btc] = 66667
          ..prices[CryptoCurrency.btcln] = 1;

        output.setCryptoAmount(lightningAmount);

        // Were the Lightning price (1) used, the fiat amount would be 0.5 USD.
        expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btcln));
        expect(output.fiatAmount, usd("33333.5"));
      });

      test("Lightning does not fall back to its own price ($displayMode)", () {
        final (:output, :prices) = build(CryptoCurrency.btcln, displayMode: displayMode)
          ..prices[CryptoCurrency.btcln] = 1;

        output.setCryptoAmount(lightningAmount);

        // Only the BTC price is consulted, and it is missing.
        expect(output.fiatAmount, isNull);
      });
    }

    test("sendAll values the full balance, not the typed amount", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");
      expect(output.fiatAmount, usd("33333.5"));

      output.setSendAll(Money.parse("1.5", CryptoCurrency.btc));

      expect(output.fiatAmount, usd("100000.5"));
    });

    test("typing an amount after sendAll drops back to the typed amount", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setSendAll(Money.parse("1.5", CryptoCurrency.btc));
      expect(output.fiatAmount, usd("100000.5"));

      output.setCryptoAmount("0.5");

      expect(output.sendAll, isFalse);
      expect(output.fiatAmount, usd("33333.5"));
    });

    test("rejects an amount with more decimals than the currency supports", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");
      expect(output.fiatAmount, usd("33333.5"));

      // Bitcoin has eight decimals, so the ninth makes Money.tryParse fail. The
      // amount clears and the fiat mirror falls back to zero, which is what
      // non-UI callers (payment URI, OCP, Cake Pay) would silently hit.
      output.setCryptoAmount("0.123456789");

      expect(output.cryptoAmount, isNull);
      expect(output.fiatAmount, Money.zero(FiatCurrency.usd));
    });

    test("keeps the sign of a negative crypto amount", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("-0.5");

      expect(output.cryptoAmount, Money.parse("-0.5", CryptoCurrency.btc));
      expect(output.fiatAmount, usd("-33333.5"));
    });

    test("a balance in another currency cannot be priced", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      // ExchangeRate.convert throws on mismatched currencies. The catch
      // swallows it, so a price being present is not enough: fiat turns null.
      output.setSendAll(Money.parse("1.5", CryptoCurrency.eth));

      expect(output.fiatAmount, isNull);
    });

    test("setting the same amount again does not recompute", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");
      expect(output.fiatAmount, usd("33333.5"));

      // The setter short-circuits when the parsed Money is unchanged, so a new
      // price alone leaves the fiat amount stale.
      prices[CryptoCurrency.btc] = 1;
      output.setCryptoAmount("0.5");

      expect(output.fiatAmount, usd("33333.5"));
    });

    test("a price that arrives later is not picked up until the amount changes", () {
      final (:output, :prices) = build(CryptoCurrency.btc);

      output.setCryptoAmount("0.5");
      expect(output.fiatAmount, isNull);

      // Nothing observes the prices map, so filling it in does not recompute
      // the mirror on its own.
      prices[CryptoCurrency.btc] = 66667;
      expect(output.fiatAmount, isNull);

      // Re-entering the same amount short-circuits too; only a different amount
      // triggers a recompute.
      output.setCryptoAmount("0.5");
      expect(output.fiatAmount, isNull);

      output.setCryptoAmount("1");

      expect(output.fiatAmount, usd("66667"));
    });

    test("recovers after a price turns invalid and then valid again", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");
      expect(output.fiatAmount, usd("33333.5"));

      // Changing the price alone does nothing; the amount has to change too.
      prices[CryptoCurrency.btc] = 0;
      output.setCryptoAmount("0.6");
      expect(output.fiatAmount, Money.zero(FiatCurrency.usd));

      prices[CryptoCurrency.btc] = 66667;
      output.setCryptoAmount("0.5");

      expect(output.fiatAmount, usd("33333.5"));
    });
  });

  group("_updateCryptoAmount via setFiatAmount", () {
    test("converts the typed fiat amount to crypto", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setFiatAmount("33333.5");

      expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btc));
    });

    test("truncates instead of rounding", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      // 0.000045 BTC is worth 3.000015 USD, yet the conversion of 3 USD is
      // truncated down to 4499 sats instead of being rounded up.
      output.setFiatAmount("3");

      expect(output.cryptoAmount, Money.parse("0.00004499", CryptoCurrency.btc));
    });

    test("keeps a sub-dollar amount instead of zeroing it", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      // 0.01 USD is 14.99... sats, which must not be dropped to null or zero.
      output.setFiatAmount("0.01");

      expect(output.cryptoAmount, Money.parse("0.00000014", CryptoCurrency.btc));
    });

    for (final displayMode in [
      BitcoinAmountDisplayMode.satoshi,
      BitcoinAmountDisplayMode.satoshiForLightning,
    ]) {
      test("Lightning uses the BTC price ($displayMode)", () {
        final (:output, :prices) = build(CryptoCurrency.btcln, displayMode: displayMode)
          ..prices[CryptoCurrency.btc] = 66667;

        output.setFiatAmount("33333.5");

        // The amount is canonical regardless of how it is displayed.
        expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btcln));
      });

      test("Lightning converts using the BTC price while keeping its own currency ($displayMode)",
          () {
        final (:output, :prices) = build(CryptoCurrency.btcln, displayMode: displayMode)
          ..prices[CryptoCurrency.btc] = 66667
          ..prices[CryptoCurrency.btcln] = 1;

        output.setFiatAmount("33333.5");

        // Were the Lightning price (1) used, this would be 33333.5 BTC.
        expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btcln));
      });

      test("Lightning does not fall back to its own price ($displayMode)", () {
        final (:output, :prices) = build(CryptoCurrency.btcln, displayMode: displayMode)
          ..prices[CryptoCurrency.btcln] = 1;

        output.setFiatAmount("10");

        expect(output.cryptoAmount, isNull);
      });
    }

    test("a missing price clears the crypto amount", () {
      final (:output, prices: _) = build(CryptoCurrency.btc);

      output.setFiatAmount("33333.5");

      expect(output.cryptoAmount, isNull);
    });

    test("a zero, negative, NaN or infinite price clears the crypto amount", () {
      for (final badPrice in [0.0, -1.0, double.nan, double.infinity, double.negativeInfinity]) {
        final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = badPrice;

        output.setFiatAmount("33333.5");

        expect(output.cryptoAmount, isNull, reason: "price $badPrice");
      }
    });

    test("an unparsable fiat amount means nothing to convert", () {
      for (final amount in ["", "abc"]) {
        final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

        output.setFiatAmount(amount);

        expect(output.fiatAmount, isNull, reason: "amount '$amount'");
        expect(output.cryptoAmount, isNull, reason: "amount '$amount'");
      }
    });

    test("a price at or above 1e21 clears the crypto amount", () {
      final (:output, :prices) = build(CryptoCurrency.shib)..prices[CryptoCurrency.shib] = 1e21;

      output.setFiatAmount("1");

      expect(output.fiatAmount, usd("1"));
      expect(output.cryptoAmount, isNull);
    });

    test("keeps the sign of a negative fiat amount", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setFiatAmount("-5");

      expect(output.cryptoAmount, Money.parse("-0.00007499", CryptoCurrency.btc));
    });

    test("recomputing from the same fiat amount is idempotent", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setFiatAmount("33333.5");
      expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btc));

      output.setFiatAmount("33333.5");

      expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btc));
    });
  });

  group("fiat currencies with three decimals", () {
    // FiatCurrency allows any decimal count; the conversion must honour it
    // instead of assuming the two decimals USD uses.
    const threeDecimalFiat = FiatCurrency(
      symbol: "X3D",
      symbolSign: "x",
      countryCode: "xxx",
      fullName: "Three Decimal Fiat",
      emoji: "x",
      decimals: 3,
    );

    test("truncates to the fiat currency's own decimals", () {
      final (:output, :prices) = build(CryptoCurrency.btc, fiatCurrency: threeDecimalFiat)
        ..prices[CryptoCurrency.btc] = 33333.333;

      output.setCryptoAmount("0.5");

      // 16666.6665 cut to three decimals, not to the two a USD quote would use.
      expect(output.fiatAmount?.decimals, 3);
      expect(output.fiatAmount, Money.parse("16666.666", threeDecimalFiat));
    });

    test("accepts an amount with three decimals", () {
      final (:output, :prices) = build(CryptoCurrency.btc, fiatCurrency: threeDecimalFiat)
        ..prices[CryptoCurrency.btc] = 33333.333;

      output.setFiatAmount("16666.667");

      expect(output.cryptoAmount, Money.parse("0.50000001", CryptoCurrency.btc));
    });

    test("rejects an amount with more decimals than the currency has", () {
      final (:output, :prices) = build(CryptoCurrency.btc, fiatCurrency: threeDecimalFiat)
        ..prices[CryptoCurrency.btc] = 33333.333;

      output.setFiatAmount("16666.6675");

      expect(output.fiatAmount, isNull);
      expect(output.cryptoAmount, isNull);
    });
  });

  group("round trips", () {
    test("crypto -> fiat -> crypto preserves the amount at an exact rate", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");
      output.setFiatAmount(output.fiatAmount!.toString());

      expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btc));
    });

    test("crypto -> fiat -> crypto loses precision when the rate does not divide evenly", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 33333.333;

      output.setCryptoAmount("0.5");

      expect(output.fiatAmount, usd("16666.66"));
      output.setFiatAmount(output.fiatAmount!.toString());

      expect(output.cryptoAmount, Money.parse("0.4999998", CryptoCurrency.btc));
    });

    test("Lightning crypto -> fiat -> crypto preserves the amount at an exact rate", () {
      final (:output, :prices) = build(CryptoCurrency.btcln)..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("0.5");
      output.setFiatAmount(output.fiatAmount!.toString());

      expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btcln));
    });

    test("Lightning crypto -> fiat -> crypto loses precision when the rate does not divide evenly", () {
      final (:output, :prices) = build(CryptoCurrency.btcln)..prices[CryptoCurrency.btc] = 33333.333;

      output.setCryptoAmount("0.5");
      expect(output.fiatAmount, usd("16666.66"));
      output.setFiatAmount(output.fiatAmount!.toString());

      expect(output.cryptoAmount, Money.parse("0.4999998", CryptoCurrency.btcln));
    });

    test("fiat -> crypto -> fiat preserves the amount at an exact rate", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setFiatAmount("33333.5");
      output.setCryptoAmount(output.cryptoAmount!.toString());

      expect(output.cryptoAmount, Money.parse("0.5", CryptoCurrency.btc));
      expect(output.fiatAmount, usd("33333.5"));
    });

    test("fiat -> crypto -> fiat keeps the typed amount when re-entered unchanged", () {
      final (:output, :prices) = build(CryptoCurrency.btc)..prices[CryptoCurrency.btc] = 66667;

      output.setFiatAmount("3");
      expect(output.cryptoAmount, Money.parse("0.00004499", CryptoCurrency.btc));

      // The setter short-circuits on an unchanged Money, so the fiat amount is
      // not rebuilt from the truncated crypto amount. Precision loss only shows
      // up when the crypto amount actually changes.
      output.setCryptoAmount(output.cryptoAmount!.toString());

      expect(output.fiatAmount, usd("3"));
    });
  });

  group("currencies with unusual rates", () {
    // SHIB is a token with 18 decimals and a price around 0.00001 USD, so it
    // exercises the fixed-point paths where a float would lose precision.
    const shibPrice = 0.00001;

    ({Output output, ObservableMap<CryptoCurrency, double> prices}) shib({
      FiatCurrency fiatCurrency = FiatCurrency.usd,
    }) =>
        build(CryptoCurrency.shib, fiatCurrency: fiatCurrency)
          ..prices[CryptoCurrency.shib] = shibPrice;

    test("a large token amount converts to fiat", () {
      final (:output, prices: _) = shib();

      output.setCryptoAmount("1000000");

      expect(output.fiatAmount, usd("10"));
    });

    test("a token amount that would overflow a 64-bit integer converts to fiat", () {
      final (:output, prices: _) = shib();

      // At 18 decimals this is 10^27 base units, far beyond 2^63: the
      // conversion must stay in BigInt.
      output.setCryptoAmount("1000000000");

      expect(output.fiatAmount, usd("10000"));
    });

    test("a token amount of the smallest unit is worth zero", () {
      final (:output, prices: _) = shib();

      // The smallest representable SHIB amount, worth 10^-23 USD.
      output.setCryptoAmount("0.000000000000000001");

      expect(output.fiatAmount, usd("0"));
    });

    test("a price with many significant digits converts to fiat", () {
      final (:output, :prices) = shib()
        ..prices[CryptoCurrency.shib] = 0.0000123456789;

      output.setCryptoAmount("1000000");

      expect(output.fiatAmount, usd("12.34"));
    });

    test("a large fiat amount converts back to tokens", () {
      final (:output, prices: _) = shib();

      output.setFiatAmount("1000000000");

      expect(output.cryptoAmount, Money.parse("100000000000000", CryptoCurrency.shib));
    });

    test("converts using the fiat currency the price is quoted in", () {
      final (:output, prices: _) = shib(fiatCurrency: FiatCurrency.eur);

      output.setCryptoAmount("1000000");

      expect(output.fiatAmount, Money.parse("10", FiatCurrency.eur));
    });

    test("a fiat amount in another currency converts back to tokens", () {
      final (:output, prices: _) = shib(fiatCurrency: FiatCurrency.eur);

      output.setFiatAmount("1");

      expect(output.cryptoAmount, Money.parse("100000", CryptoCurrency.shib));
    });

    test("a missing token price clears the fiat amount", () {
      final (:output, prices: _) = build(CryptoCurrency.shib)
        ..prices[CryptoCurrency.btc] = 66667;

      output.setCryptoAmount("1000000");

      expect(output.fiatAmount, isNull);
    });

    test("a small price stays exact instead of drifting", () {
      final (:output, :prices) = shib()..prices[CryptoCurrency.shib] = 1e-7;

      // 1e-7 is written as 0.0000001, so the quote holds USD to seven decimals:
      // the fiat side keeps 0.1 rather than losing precision.
      output.setCryptoAmount("1000000");

      expect(output.fiatAmount, usd("0.1"));
    });

    test("a small price converts back to the exact token amount", () {
      final (:output, :prices) = shib()..prices[CryptoCurrency.shib] = 1e-7;

      output.setFiatAmount("1");

      expect(output.cryptoAmount, Money.parse("10000000", CryptoCurrency.shib));
    });

    test("a large price converts to fiat", () {
      final (:output, :prices) = shib()..prices[CryptoCurrency.shib] = 1e20;

      output.setCryptoAmount("2");

      expect(output.fiatAmount, usd("200000000000000000000"));
    });

    test("a price that overflows the quote falls back to clearing the fiat amount", () {
      final (:output, :prices) = shib()..prices[CryptoCurrency.shib] = 1e21;

      // A price at or above 1e21 has no fixed-point representation, so the
      // conversion throws and _updateFiatAmount reports null.
      output.setCryptoAmount("1000000");

      expect(output.fiatAmount, isNull);
    });

    // ExchangeRate.fromAmounts stores the quote with from.decimals +
    // to.decimals places (18 + 13 = 31 for SHIB here), so the conversion is
    // exact and no digits are lost to a shortened quote.
    test("converts exactly with a price that has many decimals", () {
      final (:output, :prices) = shib()
        ..prices[CryptoCurrency.shib] = 0.0000123456789;

      output.setFiatAmount("1");

      expect(output.cryptoAmount, Money.parse("81000.00073710000670761", CryptoCurrency.shib));
    });

    test("a price so small that it collapses to zero still shows zero", () {
      final (:output, :prices) = shib()..prices[CryptoCurrency.shib] = 1e-25;

      // fiatExchangeRate writes prices below 1e-20 with toStringAsFixed(20),
      // so 1e-25 becomes "0.00000000000000000000". The price is still present,
      // which is why the fiat side shows zero instead of clearing (null).
      output.setCryptoAmount("1000000");
      expect(output.fiatAmount, Money.zero(FiatCurrency.usd));

      // The reverse direction keeps the computed zero rather than clearing.
      output.setFiatAmount("1");
      expect(output.cryptoAmount, Money.zero(CryptoCurrency.shib));
    });

    test("a 30-decimal token keeps every converted decimal", () {
      final (:output, :prices) = build(CryptoCurrency.nano)..prices[CryptoCurrency.nano] = 1e20;

      output.setFiatAmount("1");
      expect(output.cryptoAmount, Money.parse("0.00000000000000000001", CryptoCurrency.nano));

      // 1.23e-20 survives in full; the old string path cut it at twenty fraction
      // digits and dropped the trailing "23".
      output.setFiatAmount("1.23");
      expect(output.cryptoAmount, Money.parse("0.0000000000000000000123", CryptoCurrency.nano));
    });
  });

  group("cryptoAmountMoney currency mismatch", () {
    ({Output output, void Function(CryptoCurrency) setCurrency}) buildSwitchable(
      CryptoCurrency initial,
    ) {
      var current = initial;

      return (
        output: Output(wallet, appStore, fiatStore, () => current),
        setCurrency: (c) => current = c,
      );
    }

    test("returns the full balance when the currency still matches", () {
      final (:output, setCurrency: _) = buildSwitchable(CryptoCurrency.btc);

      output.setSendAll(Money.parse("1.5", CryptoCurrency.btc));

      expect(output.cryptoAmountMoney, Money.parse("1.5", CryptoCurrency.btc));
    });

    test("falls back to cryptoAmount when the full balance is in another currency", () {
      final (:output, :setCurrency) = buildSwitchable(CryptoCurrency.btc);

      output.setSendAll(Money.parse("1.5", CryptoCurrency.btc));

      setCurrency(CryptoCurrency.eth);
      output.cryptoAmount = Money.parse("2", CryptoCurrency.eth);

      expect(output.cryptoAmountMoney, Money.parse("2", CryptoCurrency.eth));
    });

    test("returns zero in the new currency when nothing matches", () {
      final (:output, :setCurrency) = buildSwitchable(CryptoCurrency.btc);

      output.setSendAll(Money.parse("1.5", CryptoCurrency.btc));

      setCurrency(CryptoCurrency.eth);

      expect(output.cryptoAmountMoney, Money.zero(CryptoCurrency.eth));
    });
  });
}
