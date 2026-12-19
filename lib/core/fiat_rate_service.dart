import "dart:async";

import "package:cake_wallet/core/fiat_conversion_service.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:mobx/mobx.dart" as mobx;

class FiatRateService {
  FiatRateService({
    required FiatConversionStore fiatConversionStore,
    required SettingsStore settingsStore,
    FiatConversionService conversionService = const FiatConversionService(),
  }) : _fiatConversionStore = fiatConversionStore,
       _settingsStore = settingsStore,
       _conversionService = conversionService {
    _disposeReaction = mobx.autorun((_) {
      final fiat = _settingsStore.fiatCurrency;
      final _ = _fiatConversionStore.prices.values.toList();
      _notify(fiat);
    });
  }

  final SettingsStore _settingsStore;
  final FiatConversionStore _fiatConversionStore;
  final FiatConversionService _conversionService;
  late final mobx.ReactionDisposer _disposeReaction;
  final StreamController<FiatCurrency> _rateChangesController =
      StreamController<FiatCurrency>.broadcast();

  FiatCurrency get currentFiat => _settingsStore.fiatCurrency;
  Stream<FiatCurrency> get rateChanges => _rateChangesController.stream;

  static const _refetchAfter = Duration(seconds: 30);
  static const _fetchTimeout = Duration(seconds: 15);

  final Map<(CryptoCurrency, FiatCurrency), ExchangeRate> _fetchedRates = {};
  final Map<(CryptoCurrency, FiatCurrency), DateTime> _fetchedAt = {};
  final Map<(CryptoCurrency, FiatCurrency), Future<void>> _inflightFetches = {};

  void _notify(FiatCurrency fiat) {
    if (_rateChangesController.isClosed) {
      return;
    }
    _rateChangesController.add(fiat);
  }

  CryptoCurrency _pricedAs(CryptoCurrency crypto) =>
      crypto == CryptoCurrency.btcln ? CryptoCurrency.btc : crypto;

  ExchangeRate? _liveRate(CryptoCurrency crypto, FiatCurrency fiat) {
    if (fiat != _settingsStore.fiatCurrency) {
      return null;
    }

    final live = _fiatConversionStore.prices[crypto];
    return live == null
        ? null
        : ExchangeRate.tryFromDouble(base: crypto, quoteCurrency: fiat, rate: live);
  }

  Future<void> ensureRateFor(CryptoCurrency crypto, FiatCurrency fiat) {
    if (_settingsStore.fiatApiMode == FiatApiMode.disabled) {
      return Future<void>.value();
    }

    final priced = _pricedAs(crypto);
    final key = (priced, fiat);
    final pending = _inflightFetches[key];
    if (pending != null) {
      return pending;
    }

    final fetchedAt = _fetchedAt[key];
    final isRecent = fetchedAt != null && DateTime.now().difference(fetchedAt) < _refetchAfter;
    if (isRecent || _liveRate(priced, fiat) != null) {
      return Future<void>.value();
    }

    final fetch = _fetchRate(priced, fiat).whenComplete(() {
      _inflightFetches.remove(key);
    });
    _inflightFetches[key] = fetch;
    return fetch;
  }

  Future<void> _fetchRate(CryptoCurrency crypto, FiatCurrency fiat) async {
    try {
      final rate = ExchangeRate.tryFromDouble(
        base: crypto,
        quoteCurrency: fiat,
        rate: await _conversionService.latestPrice(
          crypto: crypto,
          fiat: fiat,
          torOnly: _settingsStore.fiatApiMode == FiatApiMode.torOnly,
        ).timeout(_fetchTimeout),
      );

      if (rate == null) {
        printV("fiat rate fetch returned no price for $crypto/$fiat");
        return;
      }

      _fetchedRates[(crypto, fiat)] = rate;
      _fetchedAt[(crypto, fiat)] = DateTime.now();
      _notify(_settingsStore.fiatCurrency);
    } catch (e) {
      printV("failed to fetch fiat rate for $crypto/$fiat: $e");
    }
  }

  Money? convert(Money amount, Currency to) {
    if (_settingsStore.fiatApiMode == FiatApiMode.disabled) {
      return null;
    }

    final from = amount.currency;
    CryptoCurrency? crypto;
    FiatCurrency? fiat;

    if (from is CryptoCurrency && to is FiatCurrency) {
      crypto = from;
      fiat = to;
    }
    if (from is FiatCurrency && to is CryptoCurrency) {
      crypto = to;
      fiat = from;
    }
    if (crypto == null || fiat == null) {
      return null;
    }

    final priced = _pricedAs(crypto);
    final rate = _liveRate(priced, fiat) ?? _fetchedRates[(priced, fiat)];
    if (rate == null) {
      return null;
    }

    if (from == CryptoCurrency.btcln) {
      return rate.convert(Money(amount.amount, CryptoCurrency.btc));
    }
    final converted = rate.convert(amount);
    if (to == CryptoCurrency.btcln) {
      return Money(converted.amount, CryptoCurrency.btcln);
    }
    return converted;
  }

  Future<void> dispose() async {
    _disposeReaction();
    await _rateChangesController.close();
  }
}
