import "dart:convert";
import "dart:io";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_base.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" hide when;

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

class _FakeSettingsStore extends Fake implements SettingsStore {
  @override
  ObservableMap<String, bool> get pegarouteProviderStates => ObservableMap.of({});

  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;
}

class _FakeWalletAddresses extends Fake implements WalletAddresses {
  _FakeWalletAddresses(this._address);

  final String _address;

  @override
  String get addressForExchange => _address;
}

class _FakeWallet extends Fake implements WalletBase {
  _FakeWallet({required this.currency, required String exchangeAddress})
    : walletAddresses = _FakeWalletAddresses(exchangeAddress);

  @override
  final CryptoCurrency currency;

  @override
  final WalletAddresses walletAddresses;
}

class _FakeAppStore extends Fake implements AppStore {
  _FakeAppStore(this.wallet);

  @override
  final WalletBase? wallet;

  @override
  final SettingsStore settingsStore = _FakeSettingsStore();
}

PegarouteExchangeProvider _provider(
  MockProxyWrapper mock, {
  ExchangeProviderDescription description = ExchangeProviderDescription.pegaroute,
  Set<String>? enabledRouteProviders,
  List<Duration> retries = const [],
  AppStore? appStore,
}) => PegarouteExchangeProvider(
  description: description,
  routeProviders: description == ExchangeProviderDescription.pegarouteCex
      ? PegarouteExchangeProvider.cexRouteProviders
      : PegarouteExchangeProvider.decentralisedRouteProviders,
  enabledRouteProviders: enabledRouteProviders,
  settingsStore: appStore?.settingsStore,
  appStore: appStore,
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
  registrationRetryDelays: retries,
);

TradeRequest _request({
  CryptoCurrency from = CryptoCurrency.btc,
  CryptoCurrency to = CryptoCurrency.eth,
  String deposit = "2",
  String payout = "500",
  String? memo,
}) => TradeRequest(
  refundAddress: "refund-address",
  payoutAddress: "payout-address",
  depositAmount: Money.parse(deposit, from),
  payoutAmount: Money.parse(payout, to),
  isFixedRate: false,
  toAddressExtraId: memo,
);

String _quote({
  String provider = "instaswap",
  String inputAmount = "2",
  String expectedOutput = "500",
  String quoteId = pegarouteQuoteId,
  String minAmount = "0.001",
}) => jsonEncode({
  "quoteId": quoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [
    {
      "provider": provider,
      "providerType": "api-provider",
      "expectedOutput": expectedOutput,
      "estimatedTimeSeconds": 120,
      "inputAmount": inputAmount,
      "minAmount": minAmount,
      "memo": null,
      "inboundAddress": pegarouteDepositAddress,
    },
  ],
  "warnings": [],
});

String _swap(Map<String, dynamic> execution, {String provider = "instaswap"}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {"provider": provider, "expectedOutput": "500", "estimatedTimeSeconds": 120},
  "execution": execution,
  "provider": {"name": provider, "referenceId": null, "details": null},
});

String _status({
  required String internalStatus,
  String? outputAmount = "0.5",
  Map<String, dynamic>? error,
  Map<String, dynamic>? refund,
}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "internalStatus": internalStatus,
  "input": {"chain": "BTC", "token": "BTC", "amount": "2", "txHash": "source"},
  "output": {
    "chain": "ETH",
    "token": "ETH",
    "address": "payout-address",
    "amount": ?outputAmount,
    "txHash": "payout",
  },
  "error": error,
  "refund": refund,
});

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

void main() {
  group("plain deposit execution shapes", () {
    final accepted = <String, Map<String, dynamic>>{
      "evm native-transfer": {
        "family": "evm",
        "mode": "native-transfer",
        "chainId": 1,
        "to": "0x1111111111111111111111111111111111111111",
        "data": null,
        "value": {"display": "2", "baseUnits": "2000000000000000000"},
        "gasLimit": null,
        "memo": null,
        "approval": null,
        "transferAmount": null,
      },
      "evm erc20-transfer": {
        "family": "evm",
        "mode": "erc20-transfer",
        "chainId": 1,
        "to": "0x1111111111111111111111111111111111111111",
        "data": null,
        "value": null,
        "gasLimit": null,
        "memo": null,
        "approval": null,
        "transferAmount": {"display": "2", "baseUnits": "2000000"},
      },
      "utxo payment-with-memo": {
        "family": "utxo",
        "mode": "payment-with-memo",
        "to": pegarouteDepositAddress,
        "amount": {"display": "2", "baseUnits": "200000000"},
        "memo": null,
        "gasRate": null,
      },
      "solana deposit-transfer": {
        "family": "solana",
        "mode": "deposit-transfer",
        "to": "1nc1nerator11111111111111111111111111111111",
        "amount": {"display": "2", "baseUnits": "2000000000"},
        "memo": null,
      },
      "tron deposit-transfer": {
        "family": "tron",
        "mode": "deposit-transfer",
        "to": "T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb",
        "amount": {"display": "2", "baseUnits": "2000000"},
        "memo": null,
      },
      "monero other deposit-transfer": {
        "family": "other",
        "mode": "deposit-transfer",
        "chain": "XMR",
        "to": "4${"A" * 94}",
        "amount": {"display": "2", "baseUnits": "2000000000000"},
        "memo": null,
      },
    };

    final currencies = <String, CryptoCurrency>{
      "evm native-transfer": CryptoCurrency.eth,
      "evm erc20-transfer": Erc20Token(
        name: "Tether USD",
        symbol: "USDT",
        contractAddress: "0xdAC17F958D2ee523a2206206994597C13D831ec7",
        decimal: 6,
        tag: "ETH",
      ),
      "utxo payment-with-memo": CryptoCurrency.btc,
      "solana deposit-transfer": CryptoCurrency.sol,
      "tron deposit-transfer": CryptoCurrency.trx,
      "monero other deposit-transfer": CryptoCurrency.xmr,
    };

    for (final entry in accepted.entries) {
      test("accepts ${entry.key}", () async {
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) => request.method == "POST" && request.path == "/swap"
              ? MockResponse(_swap(entry.value))
              : null,
        );
        final provider = _provider(mock);
        final from = currencies[entry.key]!;

        final trade =
            await provider.createTrade(
                  request: _request(from: from, to: CryptoCurrency.eth),
                )
                as PegarouteTrade;

        expect(trade.execution.family, entry.value["family"]);
        expect(trade.depositAmount, Money.parse("2", from));
        expect(trade.fundingAddress, entry.value["to"]);
        expect(trade.providerName, "Instaswap");
      });
    }

    Future<void> expectRejected(
      Map<String, dynamic> execution, {
      CryptoCurrency from = CryptoCurrency.btc,
      String quoteInputAmount = "2",
    }) async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "GET" && request.path == "/quote") {
            return MockResponse(_quote(inputAmount: quoteInputAmount));
          }
          if (request.method == "POST" && request.path == "/swap") {
            return MockResponse(_swap(execution));
          }
          return null;
        },
      );
      final provider = _provider(mock);

      await expectLater(provider.createTrade(request: _request(from: from)), throwsA(anything));
    }

    test("rejects a memo on a source chain without memo support", () async {
      await expectRejected({
        "family": "utxo",
        "mode": "payment-with-memo",
        "to": pegarouteDepositAddress,
        "amount": {"display": "2", "baseUnits": "200000000"},
        "memo": "123",
        "gasRate": null,
      }, from: CryptoCurrency.zec);
    });

    test("rejects an EVM contract call without calldata", () async {
      await expectRejected({
        "family": "evm",
        "mode": "contract-call",
        "chainId": 1,
        "to": "0x1111111111111111111111111111111111111111",
        "data": null,
        "value": {"display": "2", "baseUnits": "2000000000000000000"},
        "gasLimit": null,
        "memo": null,
        "approval": null,
        "transferAmount": null,
      }, from: CryptoCurrency.eth);
    });

    test("rejects a mismatched EVM chainId", () async {
      await expectRejected({
        "family": "evm",
        "mode": "native-transfer",
        "chainId": 10,
        "to": "0x1111111111111111111111111111111111111111",
        "data": null,
        "value": {"display": "2", "baseUnits": "2000000000000000000"},
        "gasLimit": null,
        "memo": null,
        "approval": null,
        "transferAmount": null,
      }, from: CryptoCurrency.eth);
    });

    test("rejects an execution amount that differs from the route input", () async {
      await expectRejected({
        "family": "utxo",
        "mode": "payment-with-memo",
        "to": pegarouteDepositAddress,
        "amount": {"display": "1", "baseUnits": "100000000"},
        "memo": null,
        "gasRate": null,
      });
    });

    test("rejects a route input above the requested amount", () async {
      await expectRejected({
        "family": "utxo",
        "mode": "payment-with-memo",
        "to": pegarouteDepositAddress,
        "amount": {"display": "3", "baseUnits": "300000000"},
        "memo": null,
        "gasRate": null,
      }, quoteInputAmount: "3");
    });

    test("rejects an invalid recipient address for the source wallet", () async {
      await expectRejected({
        "family": "utxo",
        "mode": "payment-with-memo",
        "to": "0x1111111111111111111111111111111111111111",
        "amount": {"display": "2", "baseUnits": "200000000"},
        "memo": null,
        "gasRate": null,
      });
    });

    test("rejects a family that does not match the source wallet", () async {
      await expectRejected({
        "family": "evm",
        "mode": "native-transfer",
        "chainId": 1,
        "to": "0x1111111111111111111111111111111111111111",
        "data": null,
        "value": {"display": "2", "baseUnits": "200000000"},
        "gasLimit": null,
        "memo": null,
        "approval": null,
        "transferAmount": null,
      });
    });

    test("rejects a native-transfer mode for an ERC-20 source", () async {
      await expectRejected(
        {
          "family": "evm",
          "mode": "native-transfer",
          "chainId": 1,
          "to": "0x1111111111111111111111111111111111111111",
          "data": null,
          "value": {"display": "2", "baseUnits": "2000000"},
          "gasLimit": null,
          "memo": null,
          "approval": null,
          "transferAmount": null,
        },
        from: Erc20Token(
          name: "Tether USD",
          symbol: "USDT",
          contractAddress: "0xdAC17F958D2ee523a2206206994597C13D831ec7",
          decimal: 6,
          tag: "ETH",
        ),
      );
    });
  });

  group("updateTrade", () {
    final states = <String, TradeState>{
      "pending": TradeState.created,
      "submitted": TradeState.confirming,
      "executing": TradeState.exchanging,
      "confirming": TradeState.sending,
      "completed": TradeState.completed,
      "failed": TradeState.failed,
      "refunded": TradeState.refunded,
    };

    for (final entry in states.entries) {
      test("maps ${entry.key} to ${entry.value.raw}", () async {
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) => request.path == "/swap/$pegarouteSwapId"
              ? MockResponse(_status(internalStatus: entry.key))
              : null,
        );

        final trade = await _provider(mock).updateTrade(_knownTrade());

        expect(trade.state, entry.value);
        expect(trade.payoutAmount, Money.parse("0.5", CryptoCurrency.eth));
        expect(trade.isRefund, entry.key == "refunded");
      });
    }

    for (final refundStatus in ["pending", "broadcasting"]) {
      test("maps a $refundStatus refund to refund", () async {
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) => request.path == "/swap/$pegarouteSwapId"
              ? MockResponse(
                  _status(
                    internalStatus: "failed",
                    refund: {"status": refundStatus, "chain": "BTC", "amount": "1"},
                  ),
                )
              : null,
        );

        final trade = await _provider(mock).updateTrade(_knownTrade());

        expect(trade.state, TradeState.refund);
        expect(trade.isRefund, isTrue);
      });
    }

    test("a completed refund follows internalStatus", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/swap/$pegarouteSwapId"
            ? MockResponse(
                _status(
                  internalStatus: "refunded",
                  refund: {"status": "completed", "chain": "BTC", "amount": "1"},
                ),
              )
            : null,
      );

      final trade = await _provider(mock).updateTrade(_knownTrade());

      expect(trade.state, TradeState.refunded);
      expect(trade.isRefund, isTrue);
    });

    test("keeps the error userMessage on a failed trade", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/swap/$pegarouteSwapId"
            ? MockResponse(
                _status(
                  internalStatus: "failed",
                  error: {
                    "code": "TRANSACTION_FAILED",
                    "message": "raw failure",
                    "userMessage": "The swap failed on chain.",
                  },
                ),
              )
            : null,
      );
      final provider = _provider(mock);
      final created = await provider.createTrade(request: _request()) as PegarouteTrade;

      final updated = await provider.updateTrade(created) as PegarouteTrade;

      expect(updated.state, TradeState.failed);
      expect(updated.errorMessage, "The swap failed on chain.");
    });
  });

  group("registerTransaction", () {
    test("posts only txHash and retries network errors", () async {
      var calls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
            calls++;
            if (calls < 3) {
              throw const SocketException("network down");
            }
            return MockResponse(
              jsonEncode({
                "transactionId": pegarouteSwapId,
                "status": "submitted",
                "txHash": "0xhash",
                "recorded": true,
              }),
            );
          }
          return null;
        },
      );

      final trade = await _provider(
        mock,
        retries: const [Duration.zero, Duration.zero],
      ).registerTransaction(_knownTrade(), "0xhash");

      expect(calls, 3);
      expect(trade.txId, "0xhash");
      expect(trade.state, TradeState.confirming);
      for (final request in mock.requestsTo("/swap/$pegarouteSwapId/txhash")) {
        expect(jsonDecode(request.body!), {"txHash": "0xhash"});
      }
    });

    test("throws once the retries run out", () async {
      var calls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
            calls++;
            throw const SocketException("network down");
          }
          return null;
        },
      );

      await expectLater(
        _provider(
          mock,
          retries: const [Duration.zero],
        ).registerTransaction(_knownTrade(), "0xhash"),
        throwsA(isA<SocketException>()),
      );
      expect(calls, 2);
    });
  });

  group("errors", () {
    test("shows userMessage from the error envelope", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                pegarouteError("AMOUNT_TOO_LOW", userMessage: "The amount is too small."),
                statusCode: 400,
              )
            : null,
      );

      try {
        await _provider(mock).fetchRate(
          FloatingRateRequest(
            depositAmount: Money.parse("2", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.eth,
          ),
        );
        fail("expected an exception");
      } on ProviderHttpException catch (e) {
        expect(e.statusCode, 400);
        expect(e.message, "The amount is too small.");
      }
    });

    test("falls back to message when userMessage is empty", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                pegarouteError(
                  "PROVIDER_REJECTED",
                  message: "raw provider reason",
                  userMessage: "",
                ),
                statusCode: 400,
              )
            : null,
      );

      try {
        await _provider(mock).fetchRate(
          FloatingRateRequest(
            depositAmount: Money.parse("2", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.eth,
          ),
        );
        fail("expected an exception");
      } on ProviderHttpException catch (e) {
        expect(e.message, "raw provider reason");
      }
    });
  });

  group("re-quote and retry", () {
    for (final entry in {
      "PROVIDER_CHANGED": 409,
      "QUOTE_MISMATCH": 400,
      "QUOTE_EXPIRED": 410,
    }.entries) {
      test("re-quotes once and retries once on ${entry.key}", () async {
        var quoteCalls = 0;
        var swapCalls = 0;
        final mock = PegarouteMockProxyWrapper(
          onRoute: (request) {
            if (request.method == "GET" && request.path == "/quote") {
              quoteCalls++;
              return MockResponse(_quote(quoteId: "quote-$quoteCalls"));
            }
            if (request.method == "POST" && request.path == "/swap") {
              swapCalls++;
              if (swapCalls == 1) {
                return MockResponse(
                  pegarouteError(entry.key, userMessage: "retry me"),
                  statusCode: entry.value,
                );
              }
              return const MockResponse(pegarouteSwap);
            }
            return null;
          },
        );

        final trade = await _provider(mock).createTrade(request: _request());

        expect(trade.id, pegarouteSwapId);
        expect(quoteCalls, 2);
        expect(swapCalls, 2);
      });
    }

    test("does not retry other Post /swap errors", () async {
      var quoteCalls = 0;
      var swapCalls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "GET" && request.path == "/quote") {
            quoteCalls++;
            return MockResponse(_quote());
          }
          if (request.method == "POST" && request.path == "/swap") {
            swapCalls++;
            return MockResponse(
              pegarouteError("AMOUNT_TOO_LOW", userMessage: "too low"),
              statusCode: 400,
            );
          }
          return null;
        },
      );

      await expectLater(
        _provider(mock).createTrade(request: _request()),
        throwsA(isA<ProviderHttpException>()),
      );
      expect(quoteCalls, 1);
      expect(swapCalls, 1);
    });

    test("skips the provider until Retry-After passes after a 429", () async {
      var quoteCalls = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "GET" && request.path == "/quote") {
            quoteCalls++;
            return MockResponse(
              pegarouteError(
                "RATE_LIMITED",
                userMessage: "Too many requests",
                retryable: true,
                retryAfterSeconds: 60,
              ),
              statusCode: 429,
              headers: const {"retry-after": "60"},
            );
          }
          return null;
        },
      );
      final provider = _provider(mock);
      final request = FloatingRateRequest(
        depositAmount: Money.parse("2", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.eth,
      );

      await expectLater(provider.fetchRate(request), throwsA(isA<ProviderHttpException>()));
      await expectLater(
        provider.fetchRate(request),
        throwsA(predicate((e) => e.toString().contains("rate limited"))),
      );
      expect(quoteCalls, 1);
    });
  });

  test("only the CEX entry sends userIp=infer", () async {
    final request = FloatingRateRequest(
      depositAmount: Money.parse("2", CryptoCurrency.btc),
      payoutCurrency: CryptoCurrency.eth,
    );
    final cexMock = PegarouteMockProxyWrapper(
      onRoute: (request) =>
          request.path == "/quote" ? MockResponse(_quote(provider: "swapspace")) : null,
    );
    final cex = _provider(cexMock, description: ExchangeProviderDescription.pegarouteCex);
    await cex.fetchRate(request);
    await cex.createTrade(request: _request());

    final cexQuote = cexMock.requestsTo("/quote").single;
    expect(cexQuote.uri.queryParametersAll["userIp"], ["infer"]);
    expectPegarouteHeaders(cexQuote);
    final cexSwap = cexMock.requestsTo("/swap").single;
    expect(cexSwap.query.containsKey("userIp"), isFalse);
    expect((jsonDecode(cexSwap.body!) as Map)["userIp"], "infer");
    expectPegarouteHeaders(cexSwap);

    final dexMock = PegarouteMockProxyWrapper();
    final dex = _provider(dexMock);
    await dex.fetchRate(request);
    await dex.createTrade(request: _request());
    final dexQuote = dexMock.requestsTo("/quote").single;
    expect(dexQuote.query.containsKey("userIp"), isFalse);
    expectPegarouteHeaders(dexQuote);
    final dexSwap = dexMock.requestsTo("/swap").single;
    expect(dexSwap.query.containsKey("userIp"), isFalse);
    expect((jsonDecode(dexSwap.body!) as Map).containsKey("userIp"), isFalse);
    expectPegarouteHeaders(dexSwap);
  });

  group("route amounts with extra decimals", () {
    test("truncates a CEX route expectedOutput to the destination decimals", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                _quote(
                  provider: "swapspace",
                  inputAmount: "0.06592713",
                  expectedOutput: "0.002124302518",
                ),
              )
            : null,
      );

      final rate = await _provider(
        mock,
        description: ExchangeProviderDescription.pegarouteCex,
      ).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.06592713", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.btc,
        ),
      );

      expect(
        rate.rate.quote,
        ExchangeRate.fromAmounts(
          Money.parse("0.06592713", CryptoCurrency.eth),
          Money.parse("0.00212430", CryptoCurrency.btc),
        ).quote,
      );
    });

    test("truncates an XMR output with 15 decimals to 12", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                _quote(
                  inputAmount: "0.34134834",
                  expectedOutput: "0.152650385668805",
                ),
              )
            : null,
      );

      final rate = await _provider(mock).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.34134834", CryptoCurrency.bch),
          payoutCurrency: CryptoCurrency.xmr,
        ),
      );

      expect(
        rate.rate.quote,
        ExchangeRate.fromAmounts(
          Money.parse("0.34134834", CryptoCurrency.bch),
          Money.parse("0.152650385668", CryptoCurrency.xmr),
        ).quote,
      );
    });

    test("chooses the best route by its truncated output", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                jsonEncode({
                  "quoteId": pegarouteQuoteId,
                  "expiresAt": "2030-01-01T00:00:00.000Z",
                  "routes": [
                    {
                      "provider": "instaswap",
                      "providerType": "api-provider",
                      "expectedOutput": "0.00210981",
                      "estimatedTimeSeconds": 120,
                      "inputAmount": "0.06592713",
                      "minAmount": "0.001",
                      "memo": null,
                      "inboundAddress": pegarouteDepositAddress,
                    },
                    {
                      "provider": "thorchain",
                      "providerType": "api-provider",
                      "expectedOutput": "0.002124302518",
                      "estimatedTimeSeconds": 120,
                      "inputAmount": "0.06592713",
                      "minAmount": "0.001",
                      "memo": null,
                      "inboundAddress": pegarouteDepositAddress,
                    },
                  ],
                  "warnings": [],
                }),
              )
            : null,
      );

      final rate = await _provider(mock).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.06592713", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.btc,
        ),
      );

      expect(
        rate.rate.quote,
        ExchangeRate.fromAmounts(
          Money.parse("0.06592713", CryptoCurrency.eth),
          Money.parse("0.00212430", CryptoCurrency.btc),
        ).quote,
      );
    });

    test("rounds a minAmount with extra decimals up", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                _quote(
                  inputAmount: "2",
                  expectedOutput: "500",
                  minAmount: "0.001000000001",
                ),
              )
            : null,
      );
      final provider = _provider(mock);

      final rate = await provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.eth,
        ),
      );
      final limits = await provider.fetchLimits(
        from: CryptoCurrency.btc,
        to: CryptoCurrency.eth,
        isFixedRateMode: false,
      );

      expect(rate.limits.min, Money.parse("0.00100001", CryptoCurrency.btc));
      expect(limits.min, Money.parse("0.00100001", CryptoCurrency.btc));
    });

    test("truncates a status output amount with extra decimals", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/swap/$pegarouteSwapId"
            ? MockResponse(
                _status(
                  internalStatus: "completed",
                  outputAmount: "1.234567890123456789123",
                ),
              )
            : null,
      );

      final trade = await _provider(mock).updateTrade(_knownTrade());

      expect(
        trade.payoutAmount,
        Money.parse("1.234567890123456789", CryptoCurrency.eth),
      );
    });

    test("rejects a floating route whose inputAmount exceeds the source decimals", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                _quote(
                  inputAmount: "0.000000001",
                  expectedOutput: "500",
                ),
              )
            : null,
      );

      await expectLater(
        _provider(mock).fetchRate(
          FloatingRateRequest(
            depositAmount: Money.parse("0.00000001", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.eth,
          ),
        ),
        throwsA(
          predicate((e) => e.toString().contains("Pegaroute returned an invalid quote amount")),
        ),
      );
    });

    test("rejects a fixed-rate route whose inputAmount exceeds the source decimals", () async {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(
                _quote(
                  provider: "swapspace",
                  inputAmount: "0.000000001",
                  expectedOutput: "10",
                ),
              )
            : null,
      );

      await expectLater(
        _provider(mock, description: ExchangeProviderDescription.pegarouteCex).fetchRate(
          FixedRateRequest(
            depositCurrency: CryptoCurrency.btc,
            payoutAmount: Money.parse("10", CryptoCurrency.eth),
          ),
        ),
        throwsA(
          predicate((e) => e.toString().contains("Pegaroute returned no usable route")),
        ),
      );
    });
  });

  group("wallet sender address", () {
    const btcWallet = "bc1qzwdt09dgr5nle2fkv7h5s6axgjqpdyp5g5tumz";
    const ethWallet = "0x1111111111111111111111111111111111111111";

    test("internal quote sends the wallet exchange address and no destination", () async {
      final mock = PegarouteMockProxyWrapper();
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.btc,
          exchangeAddress: "  $btcWallet  ",
        ),
      );

      await _provider(mock, appStore: appStore).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.eth,
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query["senderAddress"], btcWallet);
      expect(quote.query.containsKey("destinationAddress"), isFalse);
    });

    test("ERC-20 deposit on an ETH wallet sends the wallet address", () async {
      final usdt = Erc20Token(
        name: "Tether USD",
        symbol: "USDT",
        contractAddress: "0xdac17f958d2ee523a2206206994597c13d831ec7",
        decimal: 6,
        tag: "ETH",
      );
      final mock = PegarouteMockProxyWrapper();
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.eth,
          exchangeAddress: ethWallet,
        ),
      );

      await _provider(mock, appStore: appStore).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", usdt),
          payoutCurrency: CryptoCurrency.eth,
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query["senderAddress"], ethWallet);
      expect(quote.query.containsKey("destinationAddress"), isFalse);
    });

    test("a deposit currency on another chain sends no sender", () async {
      final mock = PegarouteMockProxyWrapper();
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.btc,
          exchangeAddress: btcWallet,
        ),
      );

      await _provider(mock, appStore: appStore).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.xmr,
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query.containsKey("senderAddress"), isFalse);
      expect(quote.query.containsKey("destinationAddress"), isFalse);
    });

    test("external sends still use DEPOSIT without sender", () async {
      final mock = PegarouteMockProxyWrapper();
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.btc,
          exchangeAddress: btcWallet,
        ),
      );

      await _provider(mock, appStore: appStore).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.eth,
          isExternalSend: true,
          refundAddress: "refund-address",
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query["fundingType"], "DEPOSIT");
      expect(quote.query["refundAddress"], "refund-address");
      expect(quote.query.containsKey("senderAddress"), isFalse);
      expect(quote.query.containsKey("destinationAddress"), isFalse);
    });

    test("createTrade sends custom refund separately and bypasses cached quote", () async {
      var quotes = 0;
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) {
          if (request.method == "GET" && request.path == "/quote") {
            quotes++;
            return MockResponse(_quote(quoteId: "quote-$quotes"));
          }
          if (request.method == "POST" && request.path == "/swap") {
            return MockResponse(
              _swap({
                "family": "utxo",
                "mode": "payment-with-memo",
                "to": pegarouteDepositAddress,
                "amount": {"display": "2", "baseUnits": "200000000"},
                "memo": null,
                "gasRate": null,
              }),
            );
          }
          return null;
        },
      );
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.btc,
          exchangeAddress: btcWallet,
        ),
      );
      final provider = _provider(mock, appStore: appStore);

      await provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.eth,
        ),
      );
      await provider.createTrade(request: _request());

      expect(quotes, 2);
      final quoteRequests = mock.requestsTo("/quote");
      expect(quoteRequests.first.query.containsKey("refundAddress"), isFalse);
      final tradeQuote = quoteRequests.last;
      expect(tradeQuote.query["senderAddress"], btcWallet);
      expect(tradeQuote.query["refundAddress"], "refund-address");
      final swap = jsonDecode(mock.requestsTo("/swap").single.body!) as Map<String, dynamic>;
      expect(swap["quoteId"], "quote-2");
      expect(swap["senderAddress"], btcWallet);
      expect(swap["refundAddress"], "refund-address");
      expect(swap["destinationAddress"], "payout-address");
    });

    test("refund equal to sender sends no separate refundAddress", () async {
      final mock = PegarouteMockProxyWrapper();
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.btc,
          exchangeAddress: btcWallet,
        ),
      );
      final request = TradeRequest(
        refundAddress: btcWallet,
        payoutAddress: "payout-address",
        depositAmount: Money.parse("2", CryptoCurrency.btc),
        payoutAmount: Money.parse("500", CryptoCurrency.eth),
        isFixedRate: false,
      );

      await _provider(mock, appStore: appStore).createTrade(request: request);

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query["senderAddress"], btcWallet);
      expect(quote.query.containsKey("refundAddress"), isFalse);
      final swap = jsonDecode(mock.requestsTo("/swap").single.body!) as Map<String, dynamic>;
      expect(swap["senderAddress"], btcWallet);
      expect(swap.containsKey("refundAddress"), isFalse);
    });

    test("ZEC wallet with unknown addressForExchange sends no sender", () async {
      final mock = PegarouteMockProxyWrapper();
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.zec,
          exchangeAddress: "unknown addressForExchange",
        ),
      );

      await _provider(mock, appStore: appStore).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.zec),
          payoutCurrency: CryptoCurrency.eth,
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query.containsKey("senderAddress"), isFalse);
      expect(quote.query.containsKey("destinationAddress"), isFalse);
    });

    test("invalid wallet sender address is omitted", () async {
      final mock = PegarouteMockProxyWrapper();
      final appStore = _FakeAppStore(
        _FakeWallet(
          currency: CryptoCurrency.btc,
          exchangeAddress: "not-a-valid-address",
        ),
      );

      await _provider(mock, appStore: appStore).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.eth,
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query.containsKey("senderAddress"), isFalse);
    });

    test("no app store means no sender and no crash", () async {
      final mock = PegarouteMockProxyWrapper();

      await _provider(mock).fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.eth,
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query.containsKey("senderAddress"), isFalse);
      expect(quote.query.containsKey("destinationAddress"), isFalse);
    });
  });

  test("filters routes by the allowed provider set and the enabled hook", () async {
    final twoRoutes = jsonEncode({
      "quoteId": pegarouteQuoteId,
      "expiresAt": "2030-01-01T00:00:00.000Z",
      "routes": [
        {
          "provider": "instaswap",
          "providerType": "api-provider",
          "expectedOutput": "500",
          "estimatedTimeSeconds": 120,
          "inputAmount": "2",
          "minAmount": "0.001",
          "memo": null,
          "inboundAddress": pegarouteDepositAddress,
        },
        {
          "provider": "swapspace",
          "providerType": "api-provider",
          "expectedOutput": "600",
          "estimatedTimeSeconds": 120,
          "inputAmount": "2",
          "minAmount": "0.001",
          "memo": null,
          "inboundAddress": pegarouteDepositAddress,
        },
      ],
      "warnings": [],
    });
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote" ? MockResponse(twoRoutes) : null,
    );
    final request = FloatingRateRequest(
      depositAmount: Money.parse("2", CryptoCurrency.btc),
      payoutCurrency: CryptoCurrency.eth,
    );

    final provider = _provider(mock, enabledRouteProviders: {"instaswap"});
    final rate = await provider.fetchRate(request);

    expect(rate.rate.quote, Money.parse("250", CryptoCurrency.eth));
  });
}
