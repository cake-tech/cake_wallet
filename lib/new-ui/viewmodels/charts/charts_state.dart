part of "charts_bloc.dart";

@immutable
sealed class ChartsState {
  const ChartsState();
}

final class ChartsInitial extends ChartsState {
  const ChartsInitial();
}

final class ChartsDisabled extends ChartsState {
  const ChartsDisabled();
}

abstract final class ChartsStateWithData extends ChartsState {
  const ChartsStateWithData({
    required this.pinnedCurrency,
    required this.range,
    required this.sortCriterium,
    this.latestPrices = const {},
  });

  final CryptoCurrency pinnedCurrency;

  final Map<CryptoCurrency, Money> latestPrices;

  List<CryptoCurrency> get currencies;

  final PriceDataSortCriterium sortCriterium;
  final ChartRange range;

  Money? priceFor(CryptoCurrency curr) => latestPrices[curr];

  String get fiatTicker => "";

  bool get hasSingleCurrency => currencies.length == 1;

  ChartsStateWithData copyWith({
    CryptoCurrency? pinnedCurrency,
    ChartRange? range,
    PriceDataSortCriterium? sortCriterium,
  });

  ChartsLoading toLoading() => ChartsLoading(
        pinnedCurrency: pinnedCurrency,
        currencies: currencies,
        range: range,
        sortCriterium: sortCriterium,
        latestPrices: latestPrices,
        fiatTicker: fiatTicker,
      );
}

final class ChartsLoading extends ChartsStateWithData {
  const ChartsLoading({
    required super.pinnedCurrency,
    required this.currencies,
    required super.range,
    required super.sortCriterium,
    super.latestPrices,
    this.fiatTicker = "",
  });

  @override
  final List<CryptoCurrency> currencies;

  @override
  final String fiatTicker;

  @override
  ChartsLoading copyWith({
    CryptoCurrency? pinnedCurrency,
    List<CryptoCurrency>? currencies,
    ChartRange? range,
    PriceDataSortCriterium? sortCriterium,
  }) =>
      ChartsLoading(
        pinnedCurrency: pinnedCurrency ?? this.pinnedCurrency,
        currencies: currencies ?? this.currencies,
        range: range ?? this.range,
        sortCriterium: sortCriterium ?? this.sortCriterium,
        latestPrices: latestPrices,
        fiatTicker: fiatTicker,
      );
}

final class ChartsLoaded extends ChartsStateWithData {
  const ChartsLoaded({
    required super.pinnedCurrency,
    required Map<CryptoCurrency, List<PriceData>> prices,
    required super.range,
    required super.sortCriterium,
    super.latestPrices,
  }) : _prices = prices;
  final Map<CryptoCurrency, List<PriceData>> _prices;

  @override
  String get fiatTicker => _prices[_prices.keys.first]?.firstOrNull?.base.name ?? "";

  @override
  List<CryptoCurrency> get currencies {
    final list = _prices.keys.toList();
    list.sort((a, b) => sortCriterium.comparator(changeDataFor(a), changeDataFor(b), a, b));
    return list;
  }

  @override
  Money? priceFor(CryptoCurrency curr) => latestPrices[curr] ?? _prices[curr]?.lastOrNull?.quote;

  PriceChangeData changeDataFor(CryptoCurrency curr) {
    final latestPrice = _prices[curr]?.lastOrNull?.quote ?? Money.zero(FiatCurrency.usd);
    final secondLatestPrice = _prices[curr]?.firstOrNull?.quote ?? Money.zero(FiatCurrency.usd);

    final direction =
        latestPrice >= secondLatestPrice ? PriceChangeDirection.up : PriceChangeDirection.down;
    final double percentage;
    if(secondLatestPrice.isZero) {
      percentage = 0;
    } else {
      percentage =
          (((double.parse(latestPrice.toString()) - double.parse(secondLatestPrice.toString())) /
              double.parse(secondLatestPrice.toString())) * 100).abs();
    }
    final amount = (latestPrice - secondLatestPrice).abs();

    return PriceChangeData(
      direction: direction,
      amount: amount,
      percentage: percentage.toStringAsFixed(2),
    );
  }

  List<PriceData> dataFor(CryptoCurrency curr) => _prices[curr] ?? [];

  @override
  ChartsLoaded copyWith({
    CryptoCurrency? pinnedCurrency,
    Map<CryptoCurrency, List<PriceData>>? prices,
    Map<CryptoCurrency, Money>? latestPrices,
    ChartRange? range,
    PriceDataSortCriterium? sortCriterium,
  }) =>
      ChartsLoaded(
        pinnedCurrency: pinnedCurrency ?? this.pinnedCurrency,
        prices: prices ?? _prices,
        latestPrices: latestPrices ?? this.latestPrices,
        range: range ?? this.range,
        sortCriterium: sortCriterium ?? this.sortCriterium,
      );
}
