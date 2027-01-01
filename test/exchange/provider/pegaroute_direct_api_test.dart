import "dart:async";
import "dart:convert";
import "dart:io";

import "package:cake_wallet/entities/exchange_api_mode.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/provider_registry.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/rates/rate_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/trade_creator.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/utils/exchange_provider_logger.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";
import "package:shared_preferences/shared_preferences.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

class _RegistrySettings extends Fake implements SettingsStore {
  @override
  ExchangeApiMode get exchangeStatus => ExchangeApiMode.enabled;

  @override
  ObservableMap<String, bool> get trocadorProviderStates => ObservableMap.of({});
}

class _UnknownException implements Exception {
  const _UnknownException();
}

class _TradeSettings extends Fake implements SettingsStore {
  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;
}

class _TradeAppStore extends Fake implements AppStore {
  @override
  final SettingsStore settingsStore = _TradeSettings();
}

class _OneProviderRegistry extends Fake implements ExchangeProviderRegistry {
  _OneProviderRegistry(this.provider);

  final ExchangeProvider provider;

  @override
  ExchangeProvider getProvider(ExchangeProviderDescription description) => provider;
}

PegarouteExchangeProvider _provider(
  MockProxyWrapper mock, {
  ExchangeProviderDescription description = ExchangeProviderDescription.pegaroute,
  String apiKey = pegarouteTestApiKey,
  List<Duration> retries = const [],
}) => PegarouteExchangeProvider(
  description: description,
  routeProviders: description == ExchangeProviderDescription.pegarouteCex
      ? PegarouteExchangeProvider.cexRouteProviders
      : PegarouteExchangeProvider.decentralisedRouteProviders,
  proxyWrapper: mock,
  apiKey: apiKey,
  registrationRetryDelays: retries,
);

FloatingRateRequest _floating() => FloatingRateRequest(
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

Trade _knownTrade() => Trade(
  id: pegarouteSwapId,
  provider: ExchangeProviderDescription.pegaroute,
  state: TradeState.created,
  depositAmount: Money.parse("2", CryptoCurrency.btc),
  payoutAmount: Money.parse("500", CryptoCurrency.eth),
  fundingAddress: pegarouteDepositAddress,
  payoutAddress: "payout-address",
  refundAddress: "refund-address",
);

String _quoteResponse({String provider = "instaswap"}) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [
    {
      "provider": provider,
      "providerType": "api-provider",
      "expectedOutput": "500",
      "estimatedTimeSeconds": 120,
      "inputAmount": "2",
      "minAmount": "0.001",
      "memo": null,
      "inboundAddress": pegarouteDepositAddress,
    },
  ],
  "warnings": [],
});

String _swapResponse({String provider = "instaswap"}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {"provider": provider, "expectedOutput": "500", "estimatedTimeSeconds": 120},
  "execution": {
    "family": "utxo",
    "mode": "payment-with-memo",
    "to": pegarouteDepositAddress,
    "amount": {"display": "2", "baseUnits": "200000000"},
    "memo": null,
    "gasRate": null,
  },
  "provider": {"name": provider, "referenceId": null, "details": null},
});

String _txHashResponse({bool? recorded, String status = "submitted"}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": status,
  "txHash": "0xhash",
  "recorded": ?recorded,
});

String _errorBody({
  required String code,
  String message = "request failed",
  String userMessage = "Request failed.",
  bool retryable = false,
  int? retryAfterSeconds,
}) => jsonEncode({
  "error": {
    "code": code,
    "message": message,
    "userMessage": userMessage,
    "retryable": retryable,
    "retryAfterSeconds": retryAfterSeconds,
  },
});

PegarouteMockProxyWrapper _cexMock() => PegarouteMockProxyWrapper(
  onRoute: (candidate) {
    if (candidate.method == "GET" && candidate.path == "/quote") {
      return MockResponse(_quoteResponse(provider: "swapspace"));
    }
    if (candidate.method == "POST" && candidate.path == "/swap") {
      return MockResponse(_swapResponse(provider: "swapspace"));
    }
    return null;
  },
);

void main() {
  setUp(ExchangeProviderLogger.clearLogs);

  group("direct API requests", () {
    for (final description in [
      ExchangeProviderDescription.pegaroute,
      ExchangeProviderDescription.pegarouteCex,
    ]) {
      test("sends the API key on all six calls for ${description.name}", () async {
        final mock = description == ExchangeProviderDescription.pegarouteCex
            ? _cexMock()
            : PegarouteMockProxyWrapper();
        final provider = _provider(mock, description: description);

        await provider.fetchRate(_floating());
        final trade = await provider.createTrade(request: _tradeRequest());
        await provider.updateTrade(trade);
        final registered = await provider.registerTransaction(trade, "0xhash");

        expect(registered.txId, "0xhash");
        expect(registered.state, TradeState.confirming);
        expect(mock.requests.first.uri.scheme, "https");
        expect(mock.requests.first.uri.host, "api.pegaroute.com");
        final paths = mock.requests.map((request) => request.path).toSet();
        expect(
          paths,
          containsAll([
            "/chains",
            "/tokens",
            "/quote",
            "/swap",
            "/swap/$pegarouteSwapId",
            "/swap/$pegarouteSwapId/txhash",
          ]),
        );
        for (final request in mock.requests) {
          expectPegarouteHeaders(request);
        }
      });
    }

    test("sends no request without an API key and names no value", () async {
      final mock = PegarouteMockProxyWrapper();
      final provider = _provider(mock, apiKey: "");

      for (final call in <Future<Object?> Function()>[
        () => provider.fetchLimits(
          from: CryptoCurrency.btc,
          to: CryptoCurrency.eth,
          isFixedRateMode: false,
        ),
        () => provider.fetchRate(_floating()),
        () => provider.createTrade(request: _tradeRequest()),
        () => provider.updateTrade(_knownTrade()),
        () => provider.registerTransaction(_knownTrade(), "0xhash"),
      ]) {
        await expectLater(
          call(),
          throwsA(
            predicate(
              (error) =>
                  error.toString().contains("Pegaroute API key is not configured") &&
                  !error.toString().contains(pegarouteTestApiKey),
            ),
          ),
        );
      }
      expect(mock.requests, isEmpty);
    });

    test("missing API key fails before registration retries", () async {
      final mock = PegarouteMockProxyWrapper();
      final printed = <String>[];
      await runZoned(
        () async {
          await expectLater(
            _provider(
              mock,
              apiKey: "",
              retries: const [Duration.zero, Duration.zero],
            ).registerTransaction(_knownTrade(), "0xhash"),
            throwsA(
              predicate((error) =>
                  error.toString().contains("Pegaroute API key is not configured")),
            ),
          );
        },
        zoneSpecification: ZoneSpecification(print: (_, _, _, line) => printed.add(line)),
      );
      expect(mock.requests, isEmpty);
      expect(printed.join("\n"), isNot(contains("retrying")));
    });

    test("an error body without an error object keeps the HTTP message", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? const MockResponse('{"detail":"gateway"}', statusCode: 404)
            : null,
      );

      await expectLater(
        _provider(mock).fetchRate(_floating()),
        throwsA(
          isA<ProviderHttpException>().having(
            (error) => error.message,
            "message",
            'HTTP 404: {"detail":"gateway"}',
          ),
        ),
      );
    });
  });

  group("userIp=infer", () {
    test("CEX sends it on every quote and in the swap body, including after an error", () async {
      var quoteCalls = 0;
      var swapCalls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "GET" && request.path == "/quote") {
            quoteCalls++;
            return MockResponse(_quoteResponse(provider: "swapspace"));
          }
          if (request.method == "POST" && request.path == "/swap") {
            swapCalls++;
            if (swapCalls == 1) {
              return MockResponse(
                _errorBody(code: "QUOTE_EXPIRED", userMessage: "quote expired"),
                statusCode: 410,
              );
            }
            return MockResponse(_swapResponse(provider: "swapspace"));
          }
          return null;
        },
      );
      final provider = _provider(mock, description: ExchangeProviderDescription.pegarouteCex);

      await provider.fetchRate(_floating());
      await provider.createTrade(request: _tradeRequest());

      expect(quoteCalls, 2);
      expect(swapCalls, 2);
      final quotes = mock.requestsTo("/quote");
      for (final quote in quotes) {
        expect(quote.uri.queryParametersAll["userIp"], ["infer"]);
        expectPegarouteHeaders(quote);
      }
      final swaps = mock.requestsTo("/swap");
      for (final swap in swaps) {
        expect(swap.query.containsKey("userIp"), isFalse);
        expect((jsonDecode(swap.body!) as Map)["userIp"], "infer");
        expectPegarouteHeaders(swap);
      }
    });

    test("CEX limit re-quote sends it both times", () async {
      var quoteCalls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method != "GET" || request.path != "/quote") {
            return null;
          }
          quoteCalls++;
          if (quoteCalls == 1) {
            return MockResponse(
              jsonEncode({
                "error": {
                  "code": "AMOUNT_TOO_LOW",
                  "message": "below minimum",
                  "userMessage": "Amount is below the minimum.",
                  "retryable": false,
                  "retryAfterSeconds": null,
                  "provider": "swapspace",
                  "details": {"minAmount": "3", "token": "BTC"},
                },
              }),
              statusCode: 400,
            );
          }
          return MockResponse(_quoteResponse(provider: "swapspace"));
        },
      );
      final provider = _provider(mock, description: ExchangeProviderDescription.pegarouteCex);

      await provider.fetchRate(_floating());

      final quotes = mock.requestsTo("/quote");
      expect(quotes, hasLength(2));
      for (final quote in quotes) {
        expect(quote.uri.queryParametersAll["userIp"], ["infer"]);
      }
    });

    test("decentralised entry never sends userIp or the old header", () async {
      final mock = PegarouteMockProxyWrapper();
      final provider = _provider(mock);

      await provider.fetchRate(_floating());
      await provider.createTrade(request: _tradeRequest());

      for (final request in mock.requests) {
        expect(request.query.containsKey("userIp"), isFalse);
        expectPegarouteHeaders(request);
      }
      final swap = mock.requestsTo("/swap").single;
      expect((jsonDecode(swap.body!) as Map).containsKey("userIp"), isFalse);
    });
  });

  test("both entries are listed, also in a build without a key", () async {
    SharedPreferences.setMockInitialValues({});
    final registry = ExchangeProviderRegistry(
      sharedPreferences: await SharedPreferences.getInstance(),
      settingsStore: _RegistrySettings(),
    );

    const entries = [
      ExchangeProviderDescription.pegaroute,
      ExchangeProviderDescription.pegarouteCex,
    ];
    expect(registry.allProviders, containsAll(entries));
    expect(registry.enabledProviders, containsAll(entries));
    for (final entry in entries) {
      expect(registry.getProvider(entry).description, entry);
    }
  });

  group("auth errors and hash registration", () {
    final authFailures = [
      (
        status: 401,
        body: _errorBody(code: "UNAUTHORIZED", userMessage: "Unauthorized."),
        code: "UNAUTHORIZED",
      ),
      (
        status: 403,
        body: _errorBody(
          code: "API_KEY_SCOPE_FORBIDDEN",
          userMessage: "Swap-only key cannot use this endpoint.",
        ),
        code: "API_KEY_SCOPE_FORBIDDEN",
      ),
    ];

    for (final failure in authFailures) {
      test("${failure.status} ${failure.code} makes no quote retry and no rate", () async {
        var quoteCalls = 0;
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) {
            if (request.method == "GET" && request.path == "/quote") {
              quoteCalls++;
              return MockResponse(failure.body, statusCode: failure.status);
            }
            return null;
          },
        );
        final provider = _provider(mock);
        final cubit = RateCubit(registry: _OneProviderRegistry(provider));
        addTearDown(cubit.close);

        await cubit.fetchRates(
          [ExchangeProviderDescription.pegaroute],
          _floating(),
          isExternalSend: false,
        );

        expect(cubit.state, isA<RatesNotFound>());
        expect(quoteCalls, 1);
        expect(mock.requestsTo("/quote"), hasLength(1));
      });

      test("${failure.status} ${failure.code} makes no new quote in createTrade", () async {
        var quoteCalls = 0;
        var swapCalls = 0;
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) {
            if (request.method == "GET" && request.path == "/quote") {
              quoteCalls++;
              return MockResponse(_quoteResponse());
            }
            if (request.method == "POST" && request.path == "/swap") {
              swapCalls++;
              return MockResponse(failure.body, statusCode: failure.status);
            }
            return null;
          },
        );
        final provider = _provider(mock);
        await provider.fetchRate(_floating());

        await expectLater(
          provider.createTrade(request: _tradeRequest()),
          throwsA(isA<ProviderHttpException>()),
        );
        expect(quoteCalls, 1);
        expect(swapCalls, 1);
      });

      test("${failure.status} ${failure.code} is not retried by registerTransaction", () async {
        var calls = 0;
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) {
            if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
              calls++;
              return MockResponse(failure.body, statusCode: failure.status);
            }
            return null;
          },
        );

        await expectLater(
          _provider(
            mock,
            retries: const [Duration.zero, Duration.zero],
          ).registerTransaction(_knownTrade(), "0xhash"),
          throwsA(isA<ProviderHttpException>()),
        );
        expect(calls, 1);
      });
    }

    test("409 TXHASH_CONFLICT is not retried", () async {
      var calls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
            calls++;
            return MockResponse(
              _errorBody(code: "TXHASH_CONFLICT", userMessage: "Hash conflict."),
              statusCode: 409,
            );
          }
          return null;
        },
      );

      await expectLater(
        _provider(
          mock,
          retries: const [Duration.zero, Duration.zero],
        ).registerTransaction(_knownTrade(), "0xhash"),
        throwsA(isA<ProviderHttpException>()),
      );
      expect(calls, 1);
    });

    for (final status in [400, 404]) {
      test("$status is not retried by registerTransaction", () async {
        var calls = 0;
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) {
            if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
              calls++;
              return MockResponse(
                _errorBody(code: status == 404 ? "NOT_FOUND" : "VALIDATION_ERROR"),
                statusCode: status,
              );
            }
            return null;
          },
        );

        await expectLater(
          _provider(
            mock,
            retries: const [Duration.zero, Duration.zero],
          ).registerTransaction(_knownTrade(), "0xhash"),
          throwsA(isA<ProviderHttpException>()),
        );
        expect(calls, 1);
      });
    }

    for (final status in [408, 429, 500, 503]) {
      test("$status is retried and can succeed", () async {
        var calls = 0;
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) {
            if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
              calls++;
              if (calls == 1) {
                return MockResponse(
                  _errorBody(
                    code: status == 429 ? "RATE_LIMITED" : "INTERNAL_ERROR",
                    retryable: true,
                    retryAfterSeconds: 0,
                  ),
                  statusCode: status,
                  headers: status == 429 ? const {"retry-after": "0"} : const {},
                );
              }
              return MockResponse(_txHashResponse(recorded: true));
            }
            return null;
          },
        );

        final registered = await _provider(
          mock,
          retries: const [Duration.zero, Duration.zero],
        ).registerTransaction(_knownTrade(), "0xhash");

        expect(calls, 2);
        expect(registered.txId, "0xhash");
        expect(registered.state, TradeState.confirming);
      });
    }

    test("network error and timeout are retried", () async {
      var calls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
            calls++;
            if (calls == 1) {
              throw const SocketException("network down");
            }
            if (calls == 2) {
              throw TimeoutException("slow");
            }
            return MockResponse(_txHashResponse(recorded: true));
          }
          return null;
        },
      );

      final registered = await _provider(
        mock,
        retries: const [Duration.zero, Duration.zero],
      ).registerTransaction(_knownTrade(), "0xhash");

      expect(calls, 3);
      expect(registered.txId, "0xhash");
    });

    test("an old answer without recorded is treated as recorded", () async {
      var calls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
            calls++;
            return MockResponse(_txHashResponse());
          }
          return null;
        },
      );

      final registered = await _provider(mock).registerTransaction(_knownTrade(), "0xhash");

      expect(calls, 1);
      expect(registered.txId, "0xhash");
      expect(registered.state, TradeState.confirming);
    });

    test("connection and unknown exceptions are retried and can succeed", () async {
      var calls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
            calls++;
            if (calls == 1) {
              throw const ConnectionException("Unable to connect to server");
            }
            if (calls == 2) {
              throw const _UnknownException();
            }
            return MockResponse(_txHashResponse(recorded: true));
          }
          return null;
        },
      );

      final registered = await _provider(
        mock,
        retries: const [Duration.zero, Duration.zero],
      ).registerTransaction(_knownTrade(), "0xhash");

      expect(calls, 3);
      expect(registered.txId, "0xhash");
      expect(registered.state, TradeState.confirming);
    });

    test("decodes recorded false and uses the returned internal status", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
            return MockResponse(_txHashResponse(status: "completed", recorded: false));
          }
          return null;
        },
      );

      final registered = await _provider(mock).registerTransaction(_knownTrade(), "0xhash");

      expect(registered.txId, "0xhash");
      expect(registered.state, TradeState.completed);
    });
  });

  group("key secrecy", () {
    test("server error body and connection failures do not expose the key", () async {
      const secret = "very-secret-test-key";
      final errorMock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                _errorBody(
                  code: "UNAUTHORIZED",
                  message: "Invalid API key",
                  userMessage: "The provided API key is not valid.",
                ),
                statusCode: 401,
              )
            : null,
      );
      final provider = _provider(errorMock, apiKey: secret);
      final printed = <String>[];
      await runZoned(() async {
        try {
          await provider.fetchRate(_floating());
          fail("expected an exception");
        } catch (error) {
          expect(error.toString(), isNot(contains(secret)));
          if (error is ProviderHttpException) {
            expect(error.body, isNot(contains(secret)));
            expect(jsonEncode(error.json), isNot(contains(secret)));
          }
        }
      }, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => printed.add(line)));
      expect(printed.join("\n"), isNot(contains(secret)));

      final loggerMock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                _errorBody(
                  code: "UNAUTHORIZED",
                  message: "Invalid API key",
                  userMessage: "The provided API key is not valid.",
                ),
                statusCode: 401,
              )
            : null,
      );
      final loggedProvider = _provider(loggerMock, apiKey: secret);
      final cubit = RateCubit(registry: _OneProviderRegistry(loggedProvider));
      addTearDown(cubit.close);
      await runZoned(
        () => cubit.fetchRates(
          [ExchangeProviderDescription.pegaroute],
          _floating(),
          isExternalSend: false,
        ),
        zoneSpecification: ZoneSpecification(print: (_, _, _, line) => printed.add(line)),
      );
      expect(ExchangeProviderLogger.getLogsAsText(), isNot(contains(secret)));
      expect(ExchangeProviderLogger.getLogsAsJson(), isNot(contains(secret)));
      expect(printed.join("\n"), isNot(contains(secret)));

      final connectionMock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.path == "/quote") {
            throw const ConnectionException("Unable to connect to server");
          }
          return null;
        },
      );
      final connectionProvider = _provider(connectionMock, apiKey: secret);
      await runZoned(() async {
        try {
          await connectionProvider.fetchRate(_floating());
          fail("expected an exception");
        } catch (error) {
          expect(error.toString(), isNot(contains(secret)));
        }
      }, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => printed.add(line)));
      final connectionCubit = RateCubit(registry: _OneProviderRegistry(connectionProvider));
      addTearDown(connectionCubit.close);
      await runZoned(
        () => connectionCubit.fetchRates(
          [ExchangeProviderDescription.pegaroute],
          _floating(),
          isExternalSend: false,
        ),
        zoneSpecification: ZoneSpecification(print: (_, _, _, line) => printed.add(line)),
      );
      expect(ExchangeProviderLogger.getLogsAsText(), isNot(contains(secret)));
      expect(ExchangeProviderLogger.getLogsAsJson(), isNot(contains(secret)));
      expect(printed.join("\n"), isNot(contains(secret)));
    });

    test("createTrade error logging does not expose the key", () async {
      const secret = "very-secret-test-key";
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "GET" && request.path == "/quote") {
            return MockResponse(_quoteResponse());
          }
          if (request.method == "POST" && request.path == "/swap") {
            return MockResponse(
              _errorBody(
                code: "UNAUTHORIZED",
                message: "Invalid API key",
                userMessage: "The provided API key is not valid.",
              ),
              statusCode: 401,
            );
          }
          return null;
        },
      );
      final provider = _provider(mock, apiKey: secret);
      final creator = TradeCreator(
        appStore: _TradeAppStore(),
        registry: _OneProviderRegistry(provider),
      );
      final rate = ProviderRate(
        provider: ExchangeProviderDescription.pegaroute,
        rate: ExchangeRate.fromAmounts(
          Money.parse("2", CryptoCurrency.btc),
          Money.parse("500", CryptoCurrency.eth),
        ),
        limits: ExchangeLimits(),
      );
      final printed = <String>[];

      await expectLater(
        provider.createTrade(request: _tradeRequest()),
        throwsA(
          predicate(
            (error) =>
                error is ProviderHttpException && !error.toString().contains(secret),
          ),
        ),
      );
      await runZoned(
        () => creator.createTrade([rate], _tradeRequest()),
        zoneSpecification: ZoneSpecification(print: (_, _, _, line) => printed.add(line)),
      );

      expect(ExchangeProviderLogger.getLogsAsText(), isNot(contains(secret)));
      expect(ExchangeProviderLogger.getLogsAsJson(), isNot(contains(secret)));
      expect(printed.join("\n"), isNot(contains(secret)));
    });
  });
}
