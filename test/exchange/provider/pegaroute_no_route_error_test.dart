import "dart:convert";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "fakes.dart";
import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _minimumUserMessage = "The amount is too small to process. Minimum: 21.5355 DOGE.";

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
  ExchangeProviderDescription description = ExchangeProviderDescription.pegaroute,
  Set<String>? enabledRouteProviders,
  _Settings? settings,
}) => PegarouteExchangeProvider(
  description: description,
  routeProviders: description == ExchangeProviderDescription.pegarouteCex
      ? PegarouteExchangeProvider.cexRouteProviders
      : PegarouteExchangeProvider.decentralisedRouteProviders,
  enabledRouteProviders: enabledRouteProviders,
  settingsStore: settings,
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

String _quote({
  required String provider,
  String inputAmount = "21.5355",
  String expectedOutput = "0.5",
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

String _warningQuote(List<Map<String, dynamic>> warnings) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [],
  "warnings": warnings,
});

String _errorBody({
  required String code,
  required String message,
  required String userMessage,
  String? provider,
  Object? details,
}) {
  final error = <String, dynamic>{
    "code": code,
    "message": message,
    "userMessage": userMessage,
    "retryable": false,
    "retryAfterSeconds": null,
  };
  if (provider != null) {
    error["provider"] = provider;
  }
  if (details != null) {
    error["details"] = details;
  }
  return jsonEncode({"error": error});
}

FloatingRateRequest _dogeToBch([
  String amount = "20",
  ConfidentialMode confidentialMode = ConfidentialMode.standard,
]) => FloatingRateRequest(
  depositAmount: Money.parse(amount, CryptoCurrency.doge),
  payoutCurrency: CryptoCurrency.bch,
  confidentialMode: confidentialMode,
);

PegarouteExchangeProvider _cexProvider(MockProxyWrapper mock) =>
    _provider(mock, description: ExchangeProviderDescription.pegarouteCex);

Future<String> _fetchErrorMessage(
  PegarouteExchangeProvider provider,
  RateRequest request,
) async {
  try {
    await provider.fetchRate(request);
  } catch (e) {
    expect(e, isA<CakeException>());
    return e.toString();
  }
  fail("expected fetchRate to throw");
}

void main() {
  test("CEX promoted AMOUNT_TOO_LOW re-quotes once at the minimum", () async {
    var quoteCalls = 0;
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) {
        if (candidate.method != "GET" || candidate.path != "/quote") {
          return null;
        }
        quoteCalls++;
        if (quoteCalls == 1) {
          expect(candidate.query["providers"], "swapspace");
          expect(candidate.query["amount"], "20");
          return MockResponse(
            _errorBody(
              code: "AMOUNT_TOO_LOW",
              message: "Amount below minimum: 21.5355 DOGE",
              userMessage: _minimumUserMessage,
              provider: "swapspace",
              details: const {"minAmount": "21.5355", "token": "DOGE"},
            ),
            statusCode: 400,
          );
        }
        expect(candidate.query["amount"], "21.5355");
        return MockResponse(_quote(provider: "swapspace"));
      },
    );

    final rate = await _cexProvider(mock).fetchRate(_dogeToBch());

    expect(rate.limits.min, Money.parse("21.5355", CryptoCurrency.doge));
    expect(mock.requestsTo("/quote"), hasLength(2));
  });

  test("decentralised pinned Instaswap rounds the minimum up to DOGE decimals", () async {
    var quoteCalls = 0;
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) {
        if (candidate.method != "GET" || candidate.path != "/quote") {
          return null;
        }
        quoteCalls++;
        expect(candidate.query["providers"], "instaswap");
        if (quoteCalls == 1) {
          return MockResponse(
            _errorBody(
              code: "AMOUNT_TOO_LOW",
              message: "Amount below minimum: 216.39030264335608 DOGE",
              userMessage: "Minimum: 216.39030264335608 DOGE.",
              provider: "instaswap",
              details: const {"minAmount": "216.39030264335608", "token": "DOGE"},
            ),
            statusCode: 400,
          );
        }
        expect(candidate.query["amount"], "216.39030265");
        return MockResponse(_quote(provider: "instaswap", inputAmount: "216.39030265"));
      },
    );
    final settings = _Settings(
      states: {"maya": false, "openocean": false, "squid": false, "thorchain": false},
    );

    final rate = await _provider(mock, settings: settings).fetchRate(_dogeToBch());

    expect(rate.limits.min, Money.parse("216.39030265", CryptoCurrency.doge));
    expect(mock.requestsTo("/quote"), hasLength(2));
  });

  test("a failed minimum re-quote keeps the original userMessage without a third request", () async {
    var quoteCalls = 0;
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) {
        if (candidate.method != "GET" || candidate.path != "/quote") {
          return null;
        }
        quoteCalls++;
        if (quoteCalls == 1) {
          return MockResponse(
            _errorBody(
              code: "AMOUNT_TOO_LOW",
              message: "Amount below minimum: 21.5355 DOGE",
              userMessage: _minimumUserMessage,
              provider: "swapspace",
              details: const {"minAmount": "21.5355", "token": "DOGE"},
            ),
            statusCode: 400,
          );
        }
        return MockResponse(
          _errorBody(
            code: "AMOUNT_TOO_LOW",
            message: "Amount below minimum: 30 DOGE",
            userMessage: "Re-quote minimum.",
            provider: "swapspace",
            details: const {"minAmount": "30", "token": "DOGE"},
          ),
          statusCode: 400,
        );
      },
    );

    await expectLater(
      _cexProvider(mock).fetchRate(_dogeToBch()),
      throwsA(
        allOf(
          isA<CakeException>(),
          predicate((e) => e.toString().contains(_minimumUserMessage)),
          predicate((e) => !e.toString().contains("Re-quote minimum")),
        ),
      ),
    );
    expect(mock.requestsTo("/quote"), hasLength(2));
  });

  test("destination-side token does not re-quote and keeps the server message", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) => candidate.path == "/quote"
          ? MockResponse(
              _errorBody(
                code: "AMOUNT_TOO_LOW",
                message: "Destination below minimum",
                userMessage: "Destination minimum.",
                provider: "swapspace",
                details: const {"minAmount": "21.5355", "token": "BCH"},
              ),
              statusCode: 400,
            )
          : null,
    );

    final message = await _fetchErrorMessage(_cexProvider(mock), _dogeToBch());

    expect(message, contains("Destination minimum."));
    expect(mock.requestsTo("/quote"), hasLength(1));
  });

  test("missing or malformed details does not re-quote or hide the server message", () async {
    for (final details in [null, "not-a-map", const {"minAmount": 21.5, "token": "DOGE"}]) {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (candidate) => candidate.path == "/quote"
            ? MockResponse(
                _errorBody(
                  code: "AMOUNT_TOO_LOW",
                  message: "Amount below minimum: 21.5355 DOGE",
                  userMessage: _minimumUserMessage,
                  provider: "swapspace",
                  details: details,
                ),
                statusCode: 400,
              )
            : null,
      );

      final message = await _fetchErrorMessage(_cexProvider(mock), _dogeToBch());

      expect(message, contains(_minimumUserMessage));
      expect(mock.requestsTo("/quote"), hasLength(1));
    }
  });

  test("a provider outside this entry does not re-quote", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) => candidate.path == "/quote"
          ? MockResponse(
              _errorBody(
                code: "AMOUNT_TOO_LOW",
                message: "Amount below minimum: 21.5355 DOGE",
                userMessage: _minimumUserMessage,
                provider: "instaswap",
                details: const {"minAmount": "21.5355", "token": "DOGE"},
              ),
              statusCode: 400,
            )
          : null,
    );

    final message = await _fetchErrorMessage(_cexProvider(mock), _dogeToBch());

    expect(message, contains("No Pegaroute route for DOGE to BCH"));
    expect(mock.requestsTo("/quote"), hasLength(1));
  });

  test("fixed rate does not re-quote at the minimum and keeps the server message", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) => candidate.path == "/quote"
          ? MockResponse(
              _errorBody(
                code: "AMOUNT_TOO_LOW",
                message: "Amount below minimum: 21.5355 DOGE",
                userMessage: _minimumUserMessage,
                provider: "swapspace",
                details: const {"minAmount": "21.5355", "token": "DOGE"},
              ),
              statusCode: 400,
            )
          : null,
    );

    final message = await _fetchErrorMessage(
      _cexProvider(mock),
      FixedRateRequest(
        depositCurrency: CryptoCurrency.doge,
        payoutAmount: Money.parse("10", CryptoCurrency.bch),
      ),
    );

    expect(message, contains(_minimumUserMessage));
    expect(mock.requestsTo("/quote"), hasLength(1));
    expect(mock.requestsTo("/quote").single.query["swapDirection"], "EXACT_OUTPUT");
  });

  test("createTrade with promoted AMOUNT_TOO_LOW does not re-quote or POST /swap", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) {
        if (candidate.path == "/quote") {
          return MockResponse(
            _errorBody(
              code: "AMOUNT_TOO_LOW",
              message: "Amount below minimum: 21.5355 DOGE",
              userMessage: _minimumUserMessage,
              provider: "swapspace",
              details: const {"minAmount": "21.5355", "token": "DOGE"},
            ),
            statusCode: 400,
          );
        }
        return null;
      },
    );

    await expectLater(
      _cexProvider(mock).createTrade(
        request: TradeRequest(
          refundAddress: "refund-address",
          payoutAddress: "payout-address",
          depositAmount: Money.parse("20", CryptoCurrency.doge),
          payoutAmount: Money.parse("0.5", CryptoCurrency.bch),
          isFixedRate: false,
        ),
      ),
      throwsA(
        allOf(
          isA<CakeException>(),
          predicate((e) => e.toString().contains(_minimumUserMessage)),
        ),
      ),
    );
    expect(mock.requestsTo("/quote"), hasLength(1));
    expect(mock.requestsTo("/swap"), isEmpty);
  });

  test("promoted CHAIN_DISABLED keeps the same message as the 200 warning form", () async {
    const userMessage = "BCH transactions are currently disabled.";
    final errorProvider = _cexProvider(
      PegarouteMockProxyWrapper(
        onRoute: (candidate) => candidate.path == "/quote"
            ? MockResponse(
                _errorBody(
                  code: "CHAIN_DISABLED",
                  message: "BCH is disabled on swapspace",
                  userMessage: userMessage,
                  provider: "swapspace",
                ),
                statusCode: 503,
              )
            : null,
      ),
    );
    final warningProvider = _cexProvider(
      PegarouteMockProxyWrapper(
        onRoute: (candidate) => candidate.path == "/quote"
            ? MockResponse(
                _warningQuote([
                  {
                    "provider": "swapspace",
                    "code": "CHAIN_DISABLED",
                    "message": "BCH is disabled on swapspace",
                    "userMessage": userMessage,
                  },
                ]),
              )
            : null,
      ),
    );

    final fromError = await _fetchErrorMessage(errorProvider, _dogeToBch());
    final fromWarning = await _fetchErrorMessage(warningProvider, _dogeToBch());

    expect(fromError, contains(userMessage));
    expect(fromWarning, contains(userMessage));
  });

  test("promoted DESTINATION_MEMO_UNSUPPORTED keeps the same message as the 200 warning form", () async {
    const userMessage = "This destination does not support a memo.";
    final errorProvider = _cexProvider(
      PegarouteMockProxyWrapper(
        onRoute: (candidate) => candidate.path == "/quote"
            ? MockResponse(
                _errorBody(
                  code: "DESTINATION_MEMO_UNSUPPORTED",
                  message: "Destination memo unsupported",
                  userMessage: userMessage,
                  provider: "swapspace",
                ),
                statusCode: 400,
              )
            : null,
      ),
    );
    final warningProvider = _cexProvider(
      PegarouteMockProxyWrapper(
        onRoute: (candidate) => candidate.path == "/quote"
            ? MockResponse(
                _warningQuote([
                  {
                    "provider": "swapspace",
                    "code": "DESTINATION_MEMO_UNSUPPORTED",
                    "message": "Destination memo unsupported",
                    "userMessage": userMessage,
                  },
                ]),
              )
            : null,
      ),
    );

    final fromError = await _fetchErrorMessage(errorProvider, _dogeToBch());
    final fromWarning = await _fetchErrorMessage(warningProvider, _dogeToBch());

    expect(fromError, contains(userMessage));
    expect(fromWarning, contains(userMessage));
  });

  test("promoted errors keep the private-mode message of the 200 warning form", () async {
    final errorProvider = _provider(
      PegarouteMockProxyWrapper(
        onRoute: (candidate) => candidate.path == "/quote"
            ? MockResponse(
                _errorBody(
                  code: "CHAIN_DISABLED",
                  message: "BCH is disabled on swapspace",
                  userMessage: "BCH transactions are currently disabled.",
                  provider: "swapspace",
                ),
                statusCode: 503,
              )
            : null,
      ),
      description: ExchangeProviderDescription.pegarouteCex,
      settings: _Settings(),
    );
    final warningProvider = _provider(
      PegarouteMockProxyWrapper(
        onRoute: (candidate) => candidate.path == "/quote"
            ? MockResponse(
                _warningQuote([
                  {
                    "provider": "swapspace",
                    "code": "CHAIN_DISABLED",
                    "message": "BCH is disabled on swapspace",
                    "userMessage": "BCH transactions are currently disabled.",
                  },
                ]),
              )
            : null,
      ),
      description: ExchangeProviderDescription.pegarouteCex,
      settings: _Settings(),
    );

    final fromError = await _fetchErrorMessage(
      errorProvider,
      _dogeToBch("20", ConfidentialMode.private),
    );
    final fromWarning = await _fetchErrorMessage(
      warningProvider,
      _dogeToBch("20", ConfidentialMode.private),
    );

    expect(fromError, contains("No private route for this pair"));
    expect(fromWarning, contains("No private route for this pair"));
  });

  test("429 is rethrown unchanged and still sets the cooldown", () async {
    var quoteCalls = 0;
    final mock = PegarouteMockProxyWrapper(
      onRoute: (candidate) {
        if (candidate.path != "/quote") {
          return null;
        }
        quoteCalls++;
        return MockResponse(
          _errorBody(
            code: "RATE_LIMITED",
            message: "Rate limit exceeded",
            userMessage: "Too many requests.",
            provider: "swapspace",
            details: const {"minAmount": "21.5355", "token": "DOGE"},
          ),
          statusCode: 429,
          headers: const {"retry-after": "60"},
        );
      },
    );
    final provider = _cexProvider(mock);

    await expectLater(provider.fetchRate(_dogeToBch()), throwsA(isA<ProviderHttpException>()));
    await expectLater(
      provider.fetchRate(_dogeToBch()),
      throwsA(predicate((e) => e.toString().contains("rate limited"))),
    );
    expect(quoteCalls, 1);
  });
}
