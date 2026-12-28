import "dart:async";
import "dart:convert";

import "package:cake_wallet/entities/exchange_api_mode.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_route_settings.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/provider_registry.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";
import "package:http/http.dart" as very_insecure_http_do_not_use show Response;
import "package:mobx/mobx.dart";
import "package:shared_preferences/shared_preferences.dart";

import "fakes.dart";
import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

class _PegarouteSettings extends FakeSettingsStore {
  _PegarouteSettings({
    Map<String, bool>? states,
    ConfidentialMode confidentialMode = ConfidentialMode.standard,
  }) : states = ObservableMap.of({...?states}),
       _confidentialMode = confidentialMode;

  final ObservableMap<String, bool> states;
  ConfidentialMode _confidentialMode;

  @override
  ObservableMap<String, bool> get pegarouteProviderStates => states;

  @override
  ConfidentialMode get confidentialMode => _confidentialMode;

  @override
  set confidentialMode(ConfidentialMode value) => _confidentialMode = value;

  @override
  Future<void> setPegarouteProviderState(String providerName, bool state) {
    states[providerName] = state;
    return Future.value();
  }

  @override
  Future<void> setConfidentialMode(ConfidentialMode mode) {
    _confidentialMode = mode;
    return Future.value();
  }
}

class _RegistrySettings extends Fake implements SettingsStore {
  @override
  ExchangeApiMode get exchangeStatus => ExchangeApiMode.enabled;

  @override
  ObservableMap<String, bool> get pegarouteProviderStates => ObservableMap.of({});

  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;

  @override
  ObservableMap<String, bool> get trocadorProviderStates => ObservableMap.of({});
}

PegarouteExchangeProvider _provider(
  MockProxyWrapper mock, {
  required _PegarouteSettings settings,
  ExchangeProviderDescription description = ExchangeProviderDescription.pegaroute,
}) => PegarouteExchangeProvider(
  description: description,
  routeProviders: description == ExchangeProviderDescription.pegarouteCex
      ? PegarouteExchangeProvider.cexRouteProviders
      : PegarouteExchangeProvider.decentralisedRouteProviders,
  settingsStore: settings,
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

class _DelayedStandardQuoteProxy extends PegarouteMockProxyWrapper {
  _DelayedStandardQuoteProxy({required this.delayStandardQuote, super.onRoute});

  final Completer<void> delayStandardQuote;

  @override
  Future<very_insecure_http_do_not_use.Response> get({
    Map<String, String>? headers,
    int? portOverride,
    Uri? clearnetUri,
    Uri? onionUri,
  }) async {
    final uri = clearnetUri ?? onionUri;
    if (uri != null && uri.path == "/quote" && !uri.queryParameters.containsKey("private")) {
      await delayStandardQuote.future;
    }
    return super.get(
      headers: headers,
      portOverride: portOverride,
      clearnetUri: clearnetUri,
      onionUri: onionUri,
    );
  }
}

String _quoteWithRoutes(List<Map<String, dynamic>> routes) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": routes,
  "warnings": [],
});

Map<String, dynamic> _route(String provider, String output) => {
  "provider": provider,
  "providerType": "api-provider",
  "expectedOutput": output,
  "estimatedTimeSeconds": 120,
  "inputAmount": "2",
  "minAmount": "0.001",
  "memo": null,
  "inboundAddress": pegarouteDepositAddress,
};

TradeRequest _tradeRequest({ConfidentialMode confidentialMode = ConfidentialMode.standard}) =>
    TradeRequest(
      refundAddress: "refund-address",
      payoutAddress: "payout-address",
      depositAmount: Money.parse("2", CryptoCurrency.btc),
      payoutAmount: Money.parse("500", CryptoCurrency.eth),
      isFixedRate: false,
      confidentialMode: confidentialMode,
    );

FloatingRateRequest _rateRequest({ConfidentialMode confidentialMode = ConfidentialMode.standard}) =>
    FloatingRateRequest(
      depositAmount: Money.parse("2", CryptoCurrency.btc),
      payoutCurrency: CryptoCurrency.eth,
      confidentialMode: confidentialMode,
    );

void main() {
  test("filters routes by the enabled provider toggles", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quoteWithRoutes([_route("instaswap", "500"), _route("thorchain", "600")]))
          : null,
    );
    final settings = _PegarouteSettings(states: {"instaswap": false});

    final rate = await _provider(mock, settings: settings).fetchRate(_rateRequest());

    expect(rate.rate.quote, Money.parse("300", CryptoCurrency.eth));
  });

  test("filters the CEX SwapSpace route using its provider toggle", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quoteWithRoutes([_route("swapspace", "600")]))
          : null,
    );

    await expectLater(
      _provider(
        mock,
        settings: _PegarouteSettings(states: {"swapspace": false}),
        description: ExchangeProviderDescription.pegarouteCex,
      ).fetchRate(_rateRequest()),
      throwsA(predicate((e) => e.toString().contains("No Pegaroute route"))),
    );

    final rate = await _provider(
      mock,
      settings: _PegarouteSettings(states: {"swapspace": true}),
      description: ExchangeProviderDescription.pegarouteCex,
    ).fetchRate(_rateRequest());

    expect(rate.rate.quote, Money.parse("300", CryptoCurrency.eth));
  });

  test("all toggles off returns no rate", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quoteWithRoutes([_route("instaswap", "500"), _route("thorchain", "600")]))
          : null,
    );
    final settings = _PegarouteSettings(
      states: {
        "instaswap": false,
        "thorchain": false,
        "maya": false,
        "squid": false,
        "openocean": false,
      },
    );

    await expectLater(
      _provider(mock, settings: settings).fetchRate(_rateRequest()),
      throwsA(anything),
    );
  });

  for (final entry in {
    ConfidentialMode.standard: null,
    ConfidentialMode.private: "true",
    ConfidentialMode.zk: "zk",
  }.entries) {
    test(
      "sends private=${entry.value ?? "omitted"} on quote and swap from the request mode",
      () async {
        final mock = PegarouteMockProxyWrapper();
        final opposite = entry.key == ConfidentialMode.standard
            ? ConfidentialMode.zk
            : ConfidentialMode.standard;
        final provider = _provider(mock, settings: _PegarouteSettings(confidentialMode: opposite));

        await provider.fetchRate(_rateRequest(confidentialMode: entry.key));
        await provider.createTrade(request: _tradeRequest(confidentialMode: entry.key));

        final quote = mock.requestsTo("/quote").single;
        final swap = mock.requestsTo("/swap").single;
        expect(quote.query["private"], entry.value);
        expect(swap.query["private"], entry.value);
        if (entry.value == null) {
          expect(quote.query.containsKey("private"), isFalse);
          expect(swap.query.containsKey("private"), isFalse);
        }
        final body = jsonDecode(swap.body!) as Map<String, dynamic>;
        expect(body.containsKey("private"), isFalse);
      },
    );
  }

  test("shows No private route for this pair when private mode leaves no route", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              jsonEncode({
                "quoteId": pegarouteQuoteId,
                "expiresAt": "2030-01-01T00:00:00.000Z",
                "routes": [],
                "warnings": [
                  {
                    "provider": "thorchain",
                    "code": "UNSUPPORTED_PAIR",
                    "message":
                        "Provider thorchain does not support the requested private execution mode",
                    "userMessage":
                        "This confidential execution mode is not supported on this routing provider.",
                  },
                ],
              }),
            )
          : null,
    );

    await expectLater(
      _provider(
        mock,
        settings: _PegarouteSettings(),
      ).fetchRate(_rateRequest(confidentialMode: ConfidentialMode.private)),
      throwsA(predicate((e) => e.toString().contains("No private route for this pair"))),
    );
  });

  test("requote after an expired quote keeps the request mode", () async {
    var swapCalls = 0;
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.path == "/quote") {
          return MockResponse(_quoteWithRoutes([_route("instaswap", "500")]));
        }
        if (request.path == "/swap") {
          swapCalls++;
          if (swapCalls == 1) {
            return MockResponse(pegarouteError("QUOTE_EXPIRED"), statusCode: 409);
          }
          return const MockResponse(pegarouteSwap);
        }
        return null;
      },
    );
    final provider = _provider(mock, settings: _PegarouteSettings());

    await provider.createTrade(request: _tradeRequest(confidentialMode: ConfidentialMode.zk));

    final quotes = mock.requestsTo("/quote");
    final swaps = mock.requestsTo("/swap");
    expect(quotes, hasLength(2));
    expect(quotes.every((request) => request.query["private"] == "zk"), isTrue);
    expect(swaps, hasLength(2));
    expect(swaps.every((request) => request.query["private"] == "zk"), isTrue);
  });

  test("a cached standard quote is never used for a private or ZK trade", () async {
    for (final mode in [ConfidentialMode.private, ConfidentialMode.zk]) {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.path == "/quote") {
            return MockResponse(_quoteWithRoutes([_route("instaswap", "500")]));
          }
          if (request.path == "/swap") {
            return const MockResponse(pegarouteSwap);
          }
          return null;
        },
      );
      final provider = _provider(mock, settings: _PegarouteSettings());

      await provider.fetchRate(_rateRequest());
      await provider.createTrade(request: _tradeRequest(confidentialMode: mode));

      final quotes = mock.requestsTo("/quote");
      expect(quotes, hasLength(2), reason: mode.name);
      expect(quotes.last.query["private"], mode.queryValue, reason: mode.name);
      expect(mock.requestsTo("/swap").single.query["private"], mode.queryValue, reason: mode.name);
    }
  });

  test(
    "a standard quote that arrives after switching settings cannot be used by a private trade",
    () async {
      final delay = Completer<void>();
      final mock = _DelayedStandardQuoteProxy(
        delayStandardQuote: delay,
        onRoute: (request) {
          if (request.path == "/quote") {
            return MockResponse(_quoteWithRoutes([_route("instaswap", "500")]));
          }
          if (request.path == "/swap") {
            return const MockResponse(pegarouteSwap);
          }
          return null;
        },
      );
      final settings = _PegarouteSettings();
      final provider = _provider(mock, settings: settings);

      final standardFetch = provider.fetchRate(_rateRequest());
      await Future<void>.delayed(Duration.zero);
      await settings.setConfidentialMode(ConfidentialMode.private);
      await provider.fetchRate(_rateRequest(confidentialMode: ConfidentialMode.private));
      delay.complete();
      await standardFetch;

      final quotes = mock.requestsTo("/quote");
      final standardQuote = quotes.firstWhere((request) => !request.query.containsKey("private"));
      expect(standardQuote.query.containsKey("private"), isFalse);
      await provider.createTrade(request: _tradeRequest(confidentialMode: ConfidentialMode.private));
      expect(mock.requestsTo("/swap").single.query["private"], "true");
    },
  );

  test("fetchLimits uses the current setting but cannot seed a normal swap", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.path == "/quote") {
          return MockResponse(_quoteWithRoutes([_route("instaswap", "500")]));
        }
        if (request.path == "/swap") {
          return const MockResponse(pegarouteSwap);
        }
        return null;
      },
    );
    final settings = _PegarouteSettings(confidentialMode: ConfidentialMode.private);
    final provider = _provider(mock, settings: settings);

    await provider.fetchLimits(
      from: CryptoCurrency.btc,
      to: CryptoCurrency.eth,
      isFixedRateMode: false,
    );
    expect(mock.requestsTo("/quote").single.query["private"], "true");

    await settings.setConfidentialMode(ConfidentialMode.standard);
    await provider.createTrade(request: _tradeRequest());

    final quotes = mock.requestsTo("/quote");
    expect(quotes, hasLength(2));
    expect(quotes.last.query.containsKey("private"), isFalse);
    expect(mock.requestsTo("/swap").single.query.containsKey("private"), isFalse);
  });

  test("only the Pegaroute entries support private modes", () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final registry = ExchangeProviderRegistry(
      sharedPreferences: prefs,
      settingsStore: _RegistrySettings(),
    );
    expect(
      registry.allProviders,
      containsAll([
        ExchangeProviderDescription.pegaroute,
        ExchangeProviderDescription.pegarouteCex,
      ]),
    );

    for (final description in registry.allProviders) {
      final provider = registry.getProvider(description);
      expect(
        provider.supportsConfidentialMode(ConfidentialMode.standard),
        isTrue,
        reason: "${description.name} standard",
      );
      expect(
        provider.supportsConfidentialMode(ConfidentialMode.private),
        description == ExchangeProviderDescription.pegaroute ||
            description == ExchangeProviderDescription.pegarouteCex,
        reason: "${description.name} private",
      );
      expect(
        provider.supportsConfidentialMode(ConfidentialMode.zk),
        description == ExchangeProviderDescription.pegaroute,
        reason: "${description.name} zk",
      );
    }
  });
}
