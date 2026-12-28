import "dart:async";
import "dart:convert";
import "dart:io";

import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/model/charts/price_data.dart";
import "package:cake_wallet/new-ui/model/charts/price_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_core/utils/tor/disabled.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" hide when;
import "package:mocktail/mocktail.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

class _MockSettingsStore extends Mock implements SettingsStore {}

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

/// Answers every request with the next of [replies], and with the last one from then on.
class _PriceApi implements HttpClient {
  _PriceApi(this.replies);

  final List<_Response> replies;
  final requests = <Uri>[];

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requests.add(url);
    // A reply over the network never arrives within the same turn of the event loop.
    await Future<void>.delayed(Duration.zero);
    return _Request(replies.length > 1 ? replies.removeAt(0) : replies.first);
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this._response);

  final _Response _response;

  @override
  final HttpHeaders headers = _Headers();

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();

  @override
  Future<HttpClientResponse> close() async => _response;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Headers implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, [this._body = ""]);

  /// The prices of the API at the given times.
  _Response.prices(Map<DateTime, num> prices)
    : this(
        200,
        jsonEncode({
          "results": {
            for (final MapEntry(key: time, value: price) in prices.entries)
              "${time.millisecondsSinceEpoch ~/ 1000}": price,
          },
        }),
      );

  final String _body;

  @override
  final int statusCode;

  @override
  int get contentLength => -1;

  @override
  HttpHeaders get headers => _Headers();

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => [];

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => "";

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(
    utf8.encode(_body),
  ).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> main() async {
  final dataRoot = Directory("./test/data/price_store");
  final usdc = Erc20Token(
    name: "USD Coin",
    symbol: "USDC",
    contractAddress: "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48",
    decimal: 6,
  );

  late _MockSettingsStore settingsStore;

  setUpAll(() async {
    if (dataRoot.existsSync()) {
      dataRoot.deleteSync(recursive: true);
    }
    Directory("${dataRoot.path}/cake_wallet").createSync(recursive: true);
    PathProviderPlatform.instance = _FakePathProviderPlatform(dataRoot.absolute.path);

    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initDb();

    CakeTor.instance = CakeTorDisabled();
  });

  setUp(() async {
    await db!.delete(PriceData.tableName);

    settingsStore = _MockSettingsStore();
    when(() => settingsStore.fiatApiMode).thenReturn(FiatApiMode.enabled);
  });

  tearDownAll(() {
    if (dataRoot.existsSync()) {
      dataRoot.deleteSync(recursive: true);
    }
  });

  /// Reads the price the way a row of the history does, until the store has one.
  Future<double?> priceOnceLoaded(
    _PriceApi api,
    PriceStore store,
    CryptoCurrency crypto,
    DateTime time,
  ) => HttpOverrides.runZoned(() async {
    await asyncWhen(
      (_) => store.historicalPrice(FiatCurrency.usd, crypto, time) != null,
      timeout: 5000,
    );
    return store.historicalPrice(FiatCurrency.usd, crypto, time);
  }, createHttpClient: (_) => api);

  /// Reads the price again and again, the way a row of the history does whenever it is rebuilt.
  Future<double?> priceAfterRebuilds(_PriceApi api, PriceStore store, DateTime time) =>
      HttpOverrides.runZoned(() async {
        double? price;
        for (var rebuilds = 0; rebuilds < 50 && price == null; rebuilds++) {
          price = store.historicalPrice(FiatCurrency.usd, CryptoCurrency.btc, time);
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        return price;
      }, createHttpClient: (_) => api);

  test("values a transaction at the price of the four hours it happened in", () async {
    final api = _PriceApi([
      _Response.prices({
        DateTime.utc(2024, 3, 5, 8): 61000,
        DateTime.utc(2024, 3, 5, 12): 62500.5,
        DateTime.utc(2024, 3, 5, 16): 64000,
      }),
    ]);

    final price = await priceOnceLoaded(
      api,
      PriceStore(settingsStore: settingsStore),
      CryptoCurrency.btc,
      DateTime.utc(2024, 3, 5, 15, 59),
    );

    expect(price, 62500.5);
    expect(api.requests.single.queryParameters, {
      "start": "${DateTime.utc(2024).millisecondsSinceEpoch ~/ 1000}",
      "end": "${DateTime.utc(2024, 12, 31, 20).millisecondsSinceEpoch ~/ 1000}",
      "interval": "14400",
      "quote": "fiat.USD",
      "base": "crypto.BTC",
    });
  });

  test("never asks for prices after now, which the API would make up", () async {
    final now = DateTime.now().toUtc();
    final currentFourHours = DateTime.utc(now.year, now.month, now.day, now.hour ~/ 4 * 4);
    final api = _PriceApi([
      _Response.prices({currentFourHours: 44000}),
    ]);

    final price = await priceOnceLoaded(
      api,
      PriceStore(settingsStore: settingsStore),
      CryptoCurrency.btc,
      now,
    );

    expect(price, 44000);
    final end = int.parse(api.requests.single.queryParameters["end"]!);
    expect(end, lessThanOrEqualTo(DateTime.now().millisecondsSinceEpoch ~/ 1000));
  });

  test("does not ask for a time that is still ahead", () async {
    final api = _PriceApi([
      _Response.prices({DateTime.utc(2024, 3, 5, 12): 62500}),
    ]);

    final price = await priceAfterRebuilds(
      api,
      PriceStore(settingsStore: settingsStore),
      DateTime.now().add(const Duration(hours: 4)),
    );

    expect(price, isNull);
    expect(api.requests, isEmpty);
  });

  test("asks once for a time the API has no price for", () async {
    final api = _PriceApi([_Response(404, '{"error":"no rate found for pair"}')]);

    final price = await priceAfterRebuilds(
      api,
      PriceStore(settingsStore: settingsStore),
      DateTime.utc(2012, 6, 1),
    );

    expect(price, isNull);
    expect(api.requests, hasLength(1));
  });

  test("retries after an HTTP error and a malformed price response", () async {
    final api = _PriceApi([
      _Response(500),
      _Response(200, '{"results":{"invalid":62500}}'),
      _Response.prices({DateTime.utc(2024, 3, 5, 12): 62500}),
    ]);

    final price = await priceAfterRebuilds(
      api,
      PriceStore(settingsStore: settingsStore),
      DateTime.utc(2024, 3, 5, 13),
    );

    expect(price, 62500);
    expect(api.requests, hasLength(3));
  });

  test("downloads the price of a transaction made since the year was last saved", () async {
    final api = _PriceApi([
      _Response.prices({DateTime.utc(2024, 3, 5, 12): 62500}),
      _Response.prices({DateTime.utc(2024, 3, 5, 12): 62500, DateTime.utc(2024, 3, 5, 16): 64000}),
    ]);
    final earlier = DateTime.utc(2024, 3, 5, 13);
    final later = DateTime.utc(2024, 3, 5, 17);
    await priceOnceLoaded(
      api,
      PriceStore(settingsStore: settingsStore),
      CryptoCurrency.btc,
      earlier,
    );

    final store = PriceStore(settingsStore: settingsStore);
    final laterPrice = await priceOnceLoaded(api, store, CryptoCurrency.btc, later);

    expect(laterPrice, 64000);
    expect(store.historicalPrice(FiatCurrency.usd, CryptoCurrency.btc, earlier), 62500);
    expect(api.requests, hasLength(2));
  });

  test("keeps the prices of a token for the next start of the app", () async {
    final api = _PriceApi([
      _Response.prices({DateTime.utc(2024, 3, 5, 12): 0.9998}),
    ]);
    final time = DateTime.utc(2024, 3, 5, 13);
    await priceOnceLoaded(api, PriceStore(settingsStore: settingsStore), usdc, time);

    final price = await priceOnceLoaded(api, PriceStore(settingsStore: settingsStore), usdc, time);

    expect(price, 0.9998);
    expect(api.requests, hasLength(1));
  });
}
