import "dart:convert";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "fakes.dart";
import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _dexProviders = "instaswap,maya,openocean,squid,thorchain";
const _fixedDexProviders = "maya,openocean,thorchain";

class _Settings extends FakeSettingsStore {
  _Settings({Map<String, bool>? states}) : states = ObservableMap.of({...?states});

  final ObservableMap<String, bool> states;

  @override
  ObservableMap<String, bool> get pegarouteProviderStates => states;

  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;
}

PegarouteExchangeProvider _provider(
  MockProxyWrapper mock, {
  _Settings? settings,
  ExchangeProviderDescription description = ExchangeProviderDescription.pegaroute,
}) => PegarouteExchangeProvider(
  description: description,
  routeProviders: description == ExchangeProviderDescription.pegarouteCex
      ? PegarouteExchangeProvider.cexRouteProviders
      : PegarouteExchangeProvider.decentralisedRouteProviders,
  settingsStore: settings ?? _Settings(),
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

String _quote({
  String provider = "instaswap",
  String inputAmount = "2",
  String expectedOutput = "500",
}) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [
    {
      "provider": provider,
      "providerType": "api-provider",
      "expectedOutput": expectedOutput,
      "estimatedTimeSeconds": 120,
      "inputAmount": inputAmount,
      "minAmount": "0.001",
      "memo": null,
      "inboundAddress": pegarouteDepositAddress,
    },
  ],
  "warnings": [],
});

FloatingRateRequest _rateRequest() => FloatingRateRequest(
  depositAmount: Money.parse("2", CryptoCurrency.btc),
  payoutCurrency: CryptoCurrency.eth,
);

TradeRequest _tradeRequest() => TradeRequest(
  refundAddress: "refund-address",
  payoutAddress: "payout-address",
  depositAmount: Money.parse("2", CryptoCurrency.btc),
  payoutAmount: Money.parse("500", CryptoCurrency.eth),
  isFixedRate: false,
);

void main() {
  test("decentralised fetchRate sends the enabled entry providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "instaswap"))
          : null,
    );

    await _provider(mock).fetchRate(_rateRequest());

    expect(mock.requestsTo("/quote").single.query["providers"], _dexProviders);
  });

  test("CEX fetchRate sends only swapspace", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "swapspace"))
          : null,
    );

    await _provider(
      mock,
      description: ExchangeProviderDescription.pegarouteCex,
    ).fetchRate(_rateRequest());

    expect(mock.requestsTo("/quote").single.query["providers"], "swapspace");
  });

  test("only the enabled provider is sent", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "thorchain"))
          : null,
    );
    final settings = _Settings(
      states: {
        "instaswap": false,
        "maya": false,
        "openocean": false,
        "squid": false,
      },
    );

    await _provider(mock, settings: settings).fetchRate(_rateRequest());

    expect(mock.requestsTo("/quote").single.query["providers"], "thorchain");
  });

  test("fixed rate sends the enabled intersection with the fixed-rate set", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "maya"))
          : null,
    );

    await _provider(mock).fetchRate(
      FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: Money.parse("500", CryptoCurrency.eth),
      ),
    );

    final query = mock.requestsTo("/quote").single.query;
    expect(query["providers"], _fixedDexProviders);
    expect(query["swapDirection"], "EXACT_OUTPUT");
  });

  test("fetchLimits sends the candidate providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "instaswap"))
          : null,
    );

    final limits = await _provider(mock).fetchLimits(
      from: CryptoCurrency.btc,
      to: CryptoCurrency.eth,
      isFixedRateMode: false,
    );

    expect(limits.min, Money.parse("0.001", CryptoCurrency.btc));
    expect(mock.requestsTo("/quote").single.query["providers"], _dexProviders);
  });

  test("limit re-quote sends the candidate providers both times", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.path != "/quote") {
          return null;
        }
        if (request.query["amount"] == "20") {
          return MockResponse(
            jsonEncode({
              "quoteId": pegarouteQuoteId,
              "expiresAt": "2030-01-01T00:00:00.000Z",
              "routes": [],
              "warnings": [
                {
                  "provider": "thorchain",
                  "code": "AMOUNT_TOO_LOW",
                  "message": "Amount is below the minimum.",
                  "userMessage": "Amount is below the minimum.",
                  "details": {"minAmount": "25.5", "token": "BTC"},
                },
              ],
            }),
          );
        }
        return MockResponse(
          _quote(provider: "thorchain", inputAmount: "25.5"),
        );
      },
    );

    final rate = await _provider(mock).fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("20", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.eth,
      ),
    );

    final requests = mock.requestsTo("/quote");
    expect(requests, hasLength(2));
    expect(requests.map((request) => request.query["providers"]).toList(), [
      _dexProviders,
      _dexProviders,
    ]);
    expect(rate.limits.min, Money.parse("25.5", CryptoCurrency.btc));
  });

  test("createTrade quote sends the candidate providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.path == "/quote") {
          return MockResponse(_quote(provider: "instaswap"));
        }
        if (request.path == "/swap") {
          return const MockResponse(pegarouteSwap);
        }
        return null;
      },
    );

    await _provider(mock).createTrade(request: _tradeRequest());

    expect(mock.requestsTo("/quote").single.query["providers"], _dexProviders);
    expect(mock.requestsTo("/swap").single.query.containsKey("providers"), isFalse);
  });

  test("all toggles off makes no request and keeps the no-rate error", () async {
    final mock = PegarouteMockProxyWrapper();
    final settings = _Settings(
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
      throwsA(
        predicate((e) => e.toString().contains("No Pegaroute route for BTC to ETH")),
      ),
    );
    expect(mock.requests, isEmpty);
  });
}
