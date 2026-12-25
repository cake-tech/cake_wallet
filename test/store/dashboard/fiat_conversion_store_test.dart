import "dart:async";

import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockSettingsStore extends Mock implements SettingsStore {}

void main() {
  late _MockSettingsStore settingsStore;
  late FiatCurrency selectedFiat;
  late FiatApiMode fiatApiMode;
  late DateTime now;
  late int fetchCalls;
  late double nextPrice;

  FiatConversionStore makeStore({FiatPriceFetcher? fetcher}) {
    return FiatConversionStore(
      settingsStore,
      fetcher: fetcher ??
          ({
            required CryptoCurrency crypto,
            required FiatCurrency fiat,
            required bool torOnly,
          }) async {
            fetchCalls++;
            return nextPrice;
          },
      now: () => now,
    );
  }

  Money oneXmr() => Money.parse("1", CryptoCurrency.xmr);

  setUp(() {
    settingsStore = _MockSettingsStore();
    selectedFiat = FiatCurrency.usd;
    fiatApiMode = FiatApiMode.enabled;
    now = DateTime.utc(2026, 1, 1);
    fetchCalls = 0;
    nextPrice = 100;
    when(() => settingsStore.fiatCurrency).thenAnswer((_) => selectedFiat);
    when(() => settingsStore.fiatApiMode).thenAnswer((_) => fiatApiMode);
  });

  test("a price fetched in the previous fiat is discarded after switching fiat", () {
    final store = makeStore();
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 100);
    expect(store.convertSync(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));
    // The cache is denominated in USD, so it must not answer for EUR.
    expect(store.convertSync(oneXmr(), FiatCurrency.eur), isNull);

    selectedFiat = FiatCurrency.eur;
    store.invalidatePrices(FiatCurrency.eur);
    // The USD fetch that was still in flight lands after the switch.
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 100);

    expect(store.prices, isEmpty);
    expect(store.convertSync(oneXmr(), FiatCurrency.eur), isNull);

    store.setPrice(CryptoCurrency.xmr, FiatCurrency.eur, 90);
    expect(store.convertSync(oneXmr(), FiatCurrency.eur), Money.parse("90", FiatCurrency.eur));
    expect(store.convertSync(oneXmr(), FiatCurrency.usd), isNull);
  });

  test("an in-flight convert does not poison the cache after switching fiat", () async {
    final completer = Completer<double>();
    final store = makeStore(
      fetcher: ({
        required CryptoCurrency crypto,
        required FiatCurrency fiat,
        required bool torOnly,
      }) =>
          completer.future,
    );

    final pending = store.convert(oneXmr(), FiatCurrency.usd);
    selectedFiat = FiatCurrency.eur;
    store.invalidatePrices(FiatCurrency.eur);
    completer.complete(100);

    // The caller displays the result under the currently selected fiat's
    // label, so a USD value landing after the switch to EUR must degrade
    // to the no-price zero instead of being served as current...
    expect(await pending, Money.zero(FiatCurrency.usd));
    // ...and it is not cached under the EUR label.
    expect(store.prices, isEmpty);
    expect(store.convertSync(oneXmr(), FiatCurrency.eur), isNull);
  });

  test("zero, negative and non-finite prices never overwrite a good price", () {
    final store = makeStore();
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 100);

    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 0);
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, -5);
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, double.nan);
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, double.infinity);

    expect(store.prices[CryptoCurrency.xmr], 100);
    expect(store.convertSync(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));
  });

  test("convert serves the cache for 30 seconds, then refetches", () async {
    final store = makeStore();

    expect(await store.convert(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));
    expect(fetchCalls, 1);

    now = now.add(const Duration(seconds: 29));
    expect(await store.convert(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));
    expect(fetchCalls, 1);

    now = now.add(const Duration(seconds: 2));
    // convertSync has no TTL: it still serves the last known price.
    expect(store.convertSync(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));

    nextPrice = 101;
    expect(await store.convert(oneXmr(), FiatCurrency.usd), Money.parse("101", FiatCurrency.usd));
    expect(fetchCalls, 2);
  });

  test("a failed refetch falls back to the stale price in the same fiat", () async {
    final store = makeStore();
    expect(await store.convert(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));

    now = now.add(const Duration(minutes: 5));
    nextPrice = 0; // fetchPrice returns 0 on failure
    expect(await store.convert(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));
    expect(store.prices[CryptoCurrency.xmr], 100);
  });

  test("an in-flight fiat-to-crypto convert still converts after switching fiat", () async {
    final completer = Completer<double>();
    final store = makeStore(
      fetcher: ({
        required CryptoCurrency crypto,
        required FiatCurrency fiat,
        required bool torOnly,
      }) =>
          completer.future,
    );

    // The crypto result is derived from an explicit USD input amount, so
    // switching the selected fiat does not invalidate it.
    final pending = store.convert(Money.parse("100", FiatCurrency.usd), CryptoCurrency.xmr);
    selectedFiat = FiatCurrency.eur;
    store.invalidatePrices(FiatCurrency.eur);
    completer.complete(100);

    expect(await pending, Money.parse("1", CryptoCurrency.xmr));
    expect(store.prices, isEmpty);
  });

  test("convert never serves a fiat amount in a fiat that is not selected", () async {
    final store = makeStore();
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 100);

    selectedFiat = FiatCurrency.eur;
    expect(await store.convert(oneXmr(), FiatCurrency.usd), Money.zero(FiatCurrency.usd));
  });

  test("invalidatePrices keeps prices already denominated in that fiat", () {
    final store = makeStore();
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 100);

    // Re-registering the fiat-change reaction (repeated bootstrapOnline)
    // invalidates with the still-selected fiat and must not drop prices
    // the periodic update will not immediately refetch.
    store.invalidatePrices(FiatCurrency.usd);

    expect(store.prices[CryptoCurrency.xmr], 100);
    expect(store.convertSync(oneXmr(), FiatCurrency.usd), Money.parse("100", FiatCurrency.usd));
  });

  test("invalidatePrices empties the cache until prices are refetched", () {
    final store = makeStore();
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 100);

    selectedFiat = FiatCurrency.uah;
    store.invalidatePrices(FiatCurrency.uah);

    expect(store.prices, isEmpty);
    expect(store.convertSync(oneXmr(), FiatCurrency.uah), isNull);
  });

  test("disabled fiat API never fetches and converts to zero/null", () async {
    fiatApiMode = FiatApiMode.disabled;
    final store = makeStore();
    store.setPrice(CryptoCurrency.xmr, FiatCurrency.usd, 100);

    expect(store.convertSync(oneXmr(), FiatCurrency.usd), isNull);
    expect(await store.convert(oneXmr(), FiatCurrency.usd), Money.zero(FiatCurrency.usd));
    expect(fetchCalls, 0);
  });
}
