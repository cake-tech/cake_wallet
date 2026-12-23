import "package:cake_wallet/core/fiat_conversion_service.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import 'package:cw_core/crypto_currency.dart';
import "package:cw_core/currency.dart";
import 'package:mobx/mobx.dart';

part 'fiat_conversion_store.g.dart';

/// Fetches the price of one [CryptoCurrency] denominated in a [FiatCurrency].
typedef FiatPriceFetcher = Future<double> Function({
  required CryptoCurrency crypto,
  required FiatCurrency fiat,
  required bool torOnly,
});

class FiatConversionStore = FiatConversionStoreBase with _$FiatConversionStore;

abstract class FiatConversionStoreBase with Store {
  FiatConversionStoreBase(
    this._settingsStore, {
    FiatPriceFetcher fetcher = FiatConversionService.fetchPrice,
    DateTime Function() now = DateTime.now,
  })  : prices = ObservableMap<CryptoCurrency, double>(),
        _fetcher = fetcher,
        _now = now;

  final SettingsStore _settingsStore;
  final FiatPriceFetcher _fetcher;
  final DateTime Function() _now;

  /// How long a cached price is served by [convert] before refetching.
  /// The periodic rate update only refreshes the current wallet and its
  /// tokens, so e.g. a swap destination price would otherwise never expire.
  static const _cacheTtl = Duration(seconds: 30);

  @observable
  ObservableMap<CryptoCurrency, double> prices;

  /// The fiat currency every entry in [prices] is denominated in.
  ///
  /// Invariant: [prices] only ever holds prices in this currency. All
  /// writes go through [setPrice]/[invalidatePrices], so direct readers of
  /// [prices] can never observe a price denominated in a previous fiat
  /// selection under the new selection's label.
  FiatCurrency? _pricesFiat;

  final Map<CryptoCurrency, DateTime> _fetchedAt = {};

  /// The only way to write a price into [prices].
  ///
  /// [fiat] must be the currency the price was requested in, captured
  /// before any `await`. A price requested in a fiat that is no longer
  /// selected (the user switched fiat while the fetch was in flight) is
  /// discarded, as are non-positive or non-finite values, so a failed
  /// fetch never overwrites the last good price.
  void setPrice(CryptoCurrency crypto, FiatCurrency fiat, double price) {
    if (fiat.raw != _settingsStore.fiatCurrency.raw || !price.isFinite || price <= 0) {
      return;
    }
    if (_pricesFiat?.raw != fiat.raw) {
      prices.clear();
      _fetchedAt.clear();
      _pricesFiat = fiat;
    }
    prices[crypto] = price;
    _fetchedAt[crypto] = _now();
  }

  /// Drops every cached price and labels the (now empty) cache as [fiat].
  ///
  /// Called when the selected fiat changes, before any refetch, so no
  /// reader can pair an old price with the new fiat label. Readers degrade
  /// to their existing no-price handling until prices are refetched.
  ///
  /// A no-op when the cache is already denominated in [fiat]: registering
  /// the fiat-change reaction again (a repeated bootstrapOnline) must not
  /// throw away prices that are already in the selected fiat, since the
  /// periodic rate update does not refetch immediately and never covers
  /// non-wallet currencies.
  void invalidatePrices(FiatCurrency fiat) {
    if (_pricesFiat?.raw == fiat.raw) {
      return;
    }
    prices.clear();
    _fetchedAt.clear();
    _pricesFiat = fiat;
  }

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

    // A fiat-denominated result is only served while that fiat is still
    // the selected one. Callers capture the selected fiat, await this,
    // then display the value under the currently selected fiat's label,
    // so a fetch that lands after a fiat switch must degrade to the
    // no-price zero instead of the previous fiat's value. A
    // crypto-denominated result is derived from an explicit fiat input
    // amount and stays valid.
    if (target is FiatCurrency && target.raw != _settingsStore.fiatCurrency.raw) {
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

    // Only serve the cache when it is denominated in the requested fiat.
    if (_pricesFiat?.raw != fiat.raw) {
      return null;
    }

    final price = prices[crypto];
    if (price == null || !price.isFinite || price <= 0) {
      return null;
    }

    final rate = ExchangeRate(
      base: crypto,
      quote: Money.parse(_plainDecimal(price), fiat, strictParsing: false),
    );
    return rate.convert(amount).copyWith(currency: target);
  }

  Future<double?> _price(CryptoCurrency crypto, FiatCurrency fiat) async {
    final mode = _settingsStore.fiatApiMode;
    if (mode == FiatApiMode.disabled) {
      return null;
    }

    // The cache is only usable for the fiat it is denominated in. A stale
    // entry is kept as a fallback in case the refetch fails: an old price
    // in the right fiat is better than no price, and far better than a
    // price in the wrong fiat.
    double? stale;
    if (_pricesFiat?.raw == fiat.raw) {
      final cached = prices[crypto];
      if (cached != null && cached.isFinite && cached > 0) {
        stale = cached;
        final fetchedAt = _fetchedAt[crypto];
        if (fetchedAt != null && _now().difference(fetchedAt) < _cacheTtl) {
          return cached;
        }
      }
    }

    final price = await _fetcher(
      crypto: crypto,
      fiat: fiat,
      torOnly: mode == FiatApiMode.torOnly,
    );

    if (!price.isFinite || price <= 0) {
      return stale;
    }

    // Discarded by setPrice if the selected fiat changed while fetching;
    // convert() likewise refuses to serve it as a current fiat amount.
    setPrice(crypto, fiat, price);
    return price;
  }

  static String _plainDecimal(double value) {
    final source = value.toString();
    return source.contains("e") ? value.toStringAsFixed(20) : source;
  }
}
