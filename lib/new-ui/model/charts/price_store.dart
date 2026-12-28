import "dart:async";

import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/new-ui/model/charts/datetime_extension.dart";
import "package:cake_wallet/new-ui/model/charts/price_api_client.dart";
import "package:cake_wallet/new-ui/model/charts/price_data.dart";
import "package:cake_wallet/new-ui/model/charts/util/chart_range.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:mobx/mobx.dart";

abstract class PriceSource {
  const PriceSource();

  Future<List<PriceData>> get(
    DateTime start,
    DateTime end,
    Currency from,
    Currency to,
    Duration interval,
    {required bool torOnly,}
  );

  Future<PriceData?> getLatest(
    DateTime time,
    Currency from,
    Currency to,
    {required bool torOnly,}
  );
}

mixin UpdatablePriceSource {
  Future<void> update(Iterable<PriceData> newData);
}

class DatabasePriceSource extends PriceSource with UpdatablePriceSource {
  const DatabasePriceSource();

  @override
  Future<List<PriceData>> get(
    DateTime start,
    DateTime end,
    Currency from,
    Currency to,
    Duration interval,
    {required bool torOnly,}
  ) =>
      PriceData.get(from, to, start, end);

  @override
  Future<PriceData?> getLatest(
    DateTime time,
    Currency from,
    Currency to,
    {required bool torOnly,}
  ) async =>
      (await PriceData.get(from, to, time, time)).firstOrNull;

  @override
  Future<void> update(Iterable<PriceData> newData) async {
    await PriceData.insertMany(newData);
  }
}

class ApiPriceSource extends PriceSource {
  const ApiPriceSource();

  @override
  Future<List<PriceData>> get(
    DateTime start,
    DateTime end,
    Currency from,
    Currency to,
    Duration interval, {
    required bool torOnly,
  }) async =>
      await PriceApiClient.getPrices(
        torOnly: torOnly,
        PriceRequest(beginTime: start, interval: interval, from: from, to: to),
      ) ??
      [];

  @override
  Future<PriceData?> getLatest(
    DateTime time,
    Currency from,
    Currency to,
    {required bool torOnly,}
  ) async {
    final latest = await PriceApiClient.getLatestPrice(
      LatestPriceRequest(from: to, to: from),
      torOnly: torOnly,
    );
    if (latest == null) {
      return null;
    }
    return PriceData(
      time: time,
      base: from,
      quote: Money(latest.quote.amount, to, latest.quote.decimals),
    );
  }
}

class PriceStore {
  PriceStore({required this.settingsStore});

  final SettingsStore settingsStore;

  static const priceSources = [
    // TODO InMemoryPriceSource() - easily implementable w this pattern but idk if we need to optimize this that much
    DatabasePriceSource(),
    ApiPriceSource(),
  ];

  Future<List<PriceData>> getPrices(Currency from, Currency to, ChartRange range) async {
    final Set<PriceData> data = {};

    final end = DateTime.now();
    DateTime? start;
    if (range.duration == null) {
      start = DateTime.fromMillisecondsSinceEpoch(0);
    } else {
      start = end.subtract(range.duration!);
    }
    start = _alignedStart(start, range.dataPrecision);
    final alignedStart = start;

    for (final source in priceSources) {
      final sourceData = await source.get(start!, end, from, to, range.dataPrecision,
          torOnly: settingsStore.fiatApiMode == FiatApiMode.torOnly,);
      data.addAll(sourceData);
      start = _firstUnavailablePrice(data.toList(), range.dataPrecision, start, end);
      if (start == null) {
        break;
      }
    }

    for (final source in priceSources) {
      if (source case final UpdatablePriceSource s) {
        await s.update(data);
      }
    }

    return _alignedData(alignedStart, end, data, range.dataPrecision);
  }

  static const latestPricePrecision = Duration(minutes: 5);

  Future<Money?> getLatestPrice(Currency fiat, Currency crypto) async {
    final bucket = _alignedStart(DateTime.now(), latestPricePrecision);

    for (final (index, source) in priceSources.indexed) {
      final PriceData? datum;
      try {
        datum = await source.getLatest(bucket, fiat, crypto,
            torOnly: settingsStore.fiatApiMode == FiatApiMode.torOnly,);
      } catch (e) {
        printV("failed to fetch latest price for ${crypto.apiString}: $e");
        continue;
      }
      if (datum == null) {
        continue;
      }

      try {
        for (final preferred in priceSources.take(index)) {
          if (preferred case final UpdatablePriceSource s) {
            await s.update([datum]);
          }
        }
      } catch (e) {
        printV("failed to cache latest price for ${crypto.apiString}: $e");
      }
      return datum.quote;
    }
    return null;
  }

  static const historicalPricePrecision = Duration(hours: 4);

  // fields keyed by "fiat/coin/year", e.g. "fiat.USD/crypto.BTC/2024"
  final _years = ObservableMap<String, Map<int, double>>(); // time in seconds to price
  final _loadingYears = <String>{};
  final _yearsDownloadedAt = <String, DateTime>{};

  double? historicalPrice(Currency fiat, Currency crypto, DateTime time) {
    final alignedTime = _alignedStart(time, historicalPricePrecision).toUtc();
    if (alignedTime.isAfter(DateTime.now())) {
      return null;
    }

    final key = "${fiat.apiString}/${crypto.apiString}/${alignedTime.year}";
    final prices = _years[key];
    final price = prices?[alignedTime.secondsSinceEpoch];
    final downloadedAt = _yearsDownloadedAt[key];
    final isDownloaded = downloadedAt != null && !downloadedAt.isBefore(alignedTime);
    if (price == null && !isDownloaded && _loadingYears.add(key)) {
      // load full year to hide exact time from request
      unawaited(_loadYear(key, fiat, crypto, alignedTime.year, download: prices != null));
    }
    return price;
  }

  Future<void> _loadYear(
    String key,
    Currency fiat,
    Currency crypto,
    int year, {
    required bool download,
  }) async {
    final now = DateTime.now();
    final start = DateTime.utc(year);
    final lastPrice = DateTime.utc(year + 1).subtract(historicalPricePrecision);
    final end = lastPrice.isBefore(now) ? lastPrice : now;

    final Map<int, double> yearPrices;
    try {
      if (download && !await _download(fiat, crypto, start, end, historicalPricePrecision)) {
        return;
      }

      final prices = await PriceData.get(fiat, crypto, start, end);
      yearPrices = {
        for (final price in prices)
          price.time.secondsSinceEpoch: double.parse(price.quote.toString()),
      };
    } catch (e) {
      printV("failed to load historical prices for ${crypto.apiString}: $e");
      return;
    } finally {
      _loadingYears.remove(key);
    }

    if (download) {
      _yearsDownloadedAt[key] = now;
    }
    _years[key] = yearPrices;
  }

  Future<bool> _download(
    Currency from,
    Currency to,
    DateTime start,
    DateTime end,
    Duration interval,
  ) async {
    final prices = await PriceApiClient.getPrices(
      PriceRequest(beginTime: start, endTime: end, interval: interval, from: from, to: to),
      torOnly: settingsStore.fiatApiMode == FiatApiMode.torOnly,
    );
    if (prices == null) {
      return false;
    }
    await PriceData.insertMany(prices);
    return true;
  }

  static List<PriceData> _alignedData(
    DateTime start,
    DateTime end,
    Iterable<PriceData> data,
    Duration precision,
  ) {
    final ret = data
        .where((datum) => datum.time.millisecondsSinceEpoch % precision.inMilliseconds == 0)
        .toList();
    ret.sort((a, b) => a.time.compareTo(b.time));
    return ret;
  }

  static DateTime _alignedStart(DateTime start, Duration precision) {
    final alignedStartMs =
        (start.millisecondsSinceEpoch ~/ precision.inMilliseconds) * precision.inMilliseconds;
    return DateTime.fromMillisecondsSinceEpoch(alignedStartMs);
  }

  static DateTime? _firstUnavailablePrice(
    List<PriceData> prices,
    Duration precision,
    DateTime start,
    DateTime end,
  ) {
    if (prices.isEmpty) {
      return start;
    }
    prices.sort();

    final precisionMs = precision.inMilliseconds;
    DateTime expected = start;
    for (final price in prices) {
      if (price.time.millisecondsSinceEpoch % precisionMs != 0 || price.time.isBefore(start)) {
        continue;
      }
      if (price.time.difference(expected) > precision) {
        return expected;
      }
      expected = price.time.add(precision);
    }
    if (end.difference(expected) > precision) {
      return expected;
    }

    final last = prices.last;
    printV("last.time: ${last.time.toIso8601String()} end: ${end.toIso8601String()}");
    if (last.time.isAfter(end.subtract(precision)) ||
        last.time.isAtSameMomentAs(end.subtract(precision))) {
      return null;
    }
    return last.time.add(precision);
  }
}
