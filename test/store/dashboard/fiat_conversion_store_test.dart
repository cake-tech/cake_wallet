import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/model/charts/price_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockPriceStore extends Mock implements PriceStore {}

void main() {
  final time = DateTime.utc(2024, 3, 5, 13);

  late _MockSettingsStore settingsStore;
  late _MockPriceStore priceStore;
  late FiatConversionStore store;

  setUp(() {
    settingsStore = _MockSettingsStore();
    when(() => settingsStore.fiatApiMode).thenReturn(FiatApiMode.enabled);
    when(() => settingsStore.fiatCurrency).thenReturn(FiatCurrency.eur);

    priceStore = _MockPriceStore();
    when(
      () => priceStore.historicalPrice(FiatCurrency.eur, CryptoCurrency.btc, time),
    ).thenReturn(62500);

    store = FiatConversionStore(settingsStore, priceStore);
  });

  test("gives the historical price in the currency of the user", () {
    store.prices[CryptoCurrency.btc] = 90000;

    expect(store.historicalPrice(CryptoCurrency.btc, time), 62500);
  });

  test("gives no historical price for an asset without a current one, like a scam token", () {
    expect(store.historicalPrice(CryptoCurrency.btc, time), isNull);
    verifyZeroInteractions(priceStore);
  });

  test("asks for no historical price while the fiat API is off", () {
    store.prices[CryptoCurrency.btc] = 90000;
    when(() => settingsStore.fiatApiMode).thenReturn(FiatApiMode.disabled);

    expect(store.historicalPrice(CryptoCurrency.btc, time), isNull);
    verifyZeroInteractions(priceStore);
  });
}
