import "package:cake_wallet/core/fiat_conversion_service.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/model/charts/price_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import 'package:cw_core/crypto_currency.dart';
import "package:cw_core/currency.dart";
import 'package:mobx/mobx.dart';

part 'fiat_conversion_store.g.dart';

class FiatConversionStore = FiatConversionStoreBase with _$FiatConversionStore;

abstract class FiatConversionStoreBase with Store {
  FiatConversionStoreBase(this._settingsStore, this._priceStore)
      : prices = ObservableMap<CryptoCurrency, double>();

  final SettingsStore _settingsStore;
  final PriceStore _priceStore;

  @observable
  ObservableMap<CryptoCurrency, double> prices;

  Future<Money> convert(Money amount, Currency target) async {
    final (crypto, fiat) = switch ((amount.currency, target)) {
      (final CryptoCurrency crypto, final FiatCurrency fiat) => (crypto, fiat),
      (final FiatCurrency fiat, final CryptoCurrency crypto) => (crypto, fiat),
      _ => throw ArgumentError("for now, only fiat <-> crypto conversions are supported"),
    };

    final price = await _price(crypto, fiat);
    if (price == null) {
      return Money.zero(target);
    }

    final rate = ExchangeRate(
      base: crypto,
      quote: Money.parse(_plainDecimal(price), fiat, strictParsing: false),
    );
    return rate.convert(amount).copyWith(currency: target);
  }

  Money? convertSync(Money amount, Currency target) {
    if (_settingsStore.fiatApiMode == FiatApiMode.disabled) {
      return null;
    }

    final (crypto, fiat) = switch ((amount.currency, target)) {
      (final CryptoCurrency crypto, final FiatCurrency fiat) => (crypto, fiat),
      (final FiatCurrency fiat, final CryptoCurrency crypto) => (crypto, fiat),
      _ => throw ArgumentError("for now, only fiat <-> crypto conversions are supported"),
    };

    final price = prices[crypto];
    if (price == null || price <= 0) {
      return null;
    }

    final rate = ExchangeRate(
      base: crypto,
      quote: Money.parse(_plainDecimal(price), fiat, strictParsing: false),
    );
    return rate.convert(amount).copyWith(currency: target);
  }

  double? historicalPrice(CryptoCurrency crypto, DateTime time) {
    if (_settingsStore.fiatApiMode == FiatApiMode.disabled || !prices.containsKey(crypto)) {
      return null;
    }
    return _priceStore.historicalPrice(_settingsStore.fiatCurrency, crypto, time);
  }

  Future<double?> _price(CryptoCurrency crypto, FiatCurrency fiat) async {
    final mode = _settingsStore.fiatApiMode;
    if (mode == FiatApiMode.disabled) {
      return null;
    }

    final cached = prices[crypto];
    if (cached != null && cached > 0) {
      return cached;
    }

    final price = await FiatConversionService.fetchPrice(
      crypto: crypto,
      fiat: fiat,
      torOnly: mode == FiatApiMode.torOnly,
    );

    if (price <= 0) {
      return null;
    }

    prices[crypto] = price;
    return price;
  }

  static String _plainDecimal(double value) {
    final source = value.toString();
    return source.contains("e") ? value.toStringAsFixed(20) : source;
  }
}
