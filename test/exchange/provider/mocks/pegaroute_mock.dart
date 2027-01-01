import "dart:convert";

import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";

import "../exchange_provider_suite.dart";
import "../mock_proxy_wrapper.dart";

const pegarouteSwapId = "swap-1";
const pegarouteQuoteId = "quote-1";
const pegarouteDepositAddress = "bc1qzwdt09dgr5nle2fkv7h5s6axgjqpdyp5g5tumz";
const pegarouteTestApiKey = "test-key";

void expectPegarouteHeaders(MockRequest request, {String apiKey = pegarouteTestApiKey}) {
  expect(request.headers, {
    "X-API-Key": apiKey,
    if (request.method == "POST") "Content-Type": "application/json",
  });
}
const pegarouteSourceTxHash = "source-hash";
const pegaroutePayoutTxHash = "payout-hash";

const pegarouteChains =
    '{"chains":['
    '{"id":"BTC","name":"Bitcoin","chainId":null},'
    '{"id":"LTC","name":"Litecoin","chainId":null},'
    '{"id":"BCH","name":"Bitcoin Cash","chainId":null},'
    '{"id":"DOGE","name":"Dogecoin","chainId":null},'
    '{"id":"ETH","name":"Ethereum","chainId":1},'
    '{"id":"BSC","name":"BNB Smart Chain","chainId":56},'
    '{"id":"BASE","name":"Base","chainId":8453},'
    '{"id":"ARBITRUM","name":"Arbitrum","chainId":42161},'
    '{"id":"POLYGON","name":"Polygon","chainId":137},'
    '{"id":"ROBINHOOD","name":"Robinhood","chainId":4663},'
    '{"id":"SOL","name":"Solana","chainId":null},'
    '{"id":"TRON","name":"Tron","chainId":null},'
    '{"id":"XMR","name":"Monero","chainId":null},'
    '{"id":"ZEC","name":"Zcash","chainId":null},'
    '{"id":"DASH","name":"Dash","chainId":null}'
    "]}";

const pegarouteTokensBtc = '{"chain":"BTC","tokens":[{"id":"BTC","symbol":"BTC"}]}';
const pegarouteTokensLtc = '{"chain":"LTC","tokens":[{"id":"LTC","symbol":"LTC"}]}';
const pegarouteTokensBch = '{"chain":"BCH","tokens":[{"id":"BCH","symbol":"BCH"}]}';
const pegarouteTokensDoge = '{"chain":"DOGE","tokens":[{"id":"DOGE","symbol":"DOGE"}]}';
const pegarouteTokensEth =
    '{"chain":"ETH","tokens":['
    '{"id":"ETH","symbol":"ETH"},'
    '{"id":"USDT-0xdac17f958d2ee523a2206206994597c13d831ec7","symbol":"USDT"}'
    "]}";
const pegarouteTokensTron =
    '{"chain":"TRON","tokens":['
    '{"id":"TRX","symbol":"TRX"},'
    '{"id":"USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T","symbol":"USDT"}'
    "]}";
const pegarouteTokensXmr = '{"chain":"XMR","tokens":[{"id":"XMR","symbol":"XMR"}]}';
const pegarouteTokensZec = '{"chain":"ZEC","tokens":[{"id":"ZEC","symbol":"ZEC"}]}';
const pegarouteTokensDash = '{"chain":"DASH","tokens":[{"id":"DASH","symbol":"DASH"}]}';
const pegarouteTokensSol =
    '{"chain":"SOL","tokens":['
    '{"id":"SOL","symbol":"SOL"},'
    '{"id":"USDC-EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v","symbol":"USDC"}'
    "]}";

const pegarouteQuote =
    '{"quoteId":"$pegarouteQuoteId",'
    '"expiresAt":"2030-01-01T00:00:00.000Z","routes":[{'
    '"provider":"instaswap","providerType":"api-provider","expectedOutput":"500",'
    '"estimatedTimeSeconds":120,"inputAmount":"2","fees":{},"additionalFee":null,'
    '"expiry":null,"memo":null,"inboundAddress":"$pegarouteDepositAddress",'
    '"router":null,"gasRate":null,"minAmount":"0.001"}],"warnings":[]}';

const pegarouteSwap =
    '{"transactionId":"$pegarouteSwapId","status":"pending",'
    '"providerType":"api-provider","route":{"provider":"instaswap","expectedOutput":"500",'
    '"estimatedTimeSeconds":120},"execution":{"family":"utxo","mode":"payment-with-memo",'
    '"to":"$pegarouteDepositAddress","amount":{"display":"2","baseUnits":"200000000"},'
    '"memo":null,"gasRate":null},"provider":{"name":"instaswap","referenceId":null,'
    '"details":null}}';

const pegarouteStatus =
    '{"transactionId":"$pegarouteSwapId","status":"success",'
    '"internalStatus":"completed","input":{"chain":"BTC","token":"BTC","amount":"2",'
    '"txHash":"$pegarouteSourceTxHash"},"output":{"chain":"ETH","token":"ETH",'
    '"address":"payout-address","amount":"500","txHash":"$pegaroutePayoutTxHash"},'
    '"error":null,"refund":null}';

const pegarouteNotFound =
    '{"error":{"code":"NOT_FOUND","message":"Transaction not found",'
    '"userMessage":"The requested transaction was not found.","retryable":false,'
    '"retryAfterSeconds":null}}';

String pegarouteError(
  String code, {
  String message = "provider message",
  String? userMessage = "provider user message",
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

class PegarouteMockProxyWrapper extends MockProxyWrapper {
  PegarouteMockProxyWrapper({this.onRoute});

  final MockResponse? Function(MockRequest request)? onRoute;

  @override
  MockResponse? route(MockRequest request) {
    final custom = onRoute?.call(request);
    if (custom != null) {
      return custom;
    }

    if (request.method == "GET" && request.path == "/chains") {
      return const MockResponse(pegarouteChains);
    }

    if (request.method == "GET" && request.path == "/tokens") {
      return switch (request.query["chain"]) {
        "BTC" => const MockResponse(pegarouteTokensBtc),
        "LTC" => const MockResponse(pegarouteTokensLtc),
        "BCH" => const MockResponse(pegarouteTokensBch),
        "DOGE" => const MockResponse(pegarouteTokensDoge),
        "ETH" => const MockResponse(pegarouteTokensEth),
        "TRON" => const MockResponse(pegarouteTokensTron),
        "XMR" => const MockResponse(pegarouteTokensXmr),
        "ZEC" => const MockResponse(pegarouteTokensZec),
        "DASH" => const MockResponse(pegarouteTokensDash),
        "SOL" => const MockResponse(pegarouteTokensSol),
        _ => null,
      };
    }

    if (request.method == "GET" && request.path == "/quote") {
      return const MockResponse(pegarouteQuote);
    }

    if (request.method == "POST" && request.path == "/swap") {
      return const MockResponse(pegarouteSwap);
    }

    if (request.method == "GET" && request.path == "/swap/$pegarouteSwapId") {
      return const MockResponse(pegarouteStatus);
    }

    if (request.method == "POST" && request.path == "/swap/$pegarouteSwapId/txhash") {
      final body = jsonDecode(request.body!) as Map<String, dynamic>;
      return MockResponse(
        jsonEncode({
          "transactionId": pegarouteSwapId,
          "status": "submitted",
          "txHash": body["txHash"],
          "recorded": true,
        }),
      );
    }

    if (request.method == "GET" && request.path.startsWith("/swap/")) {
      return const MockResponse(pegarouteNotFound, statusCode: 404);
    }

    return null;
  }
}

ProviderScenario pegarouteScenario() => ProviderScenario(
  title: "Pegaroute",
  build: () {
    final mock = PegarouteMockProxyWrapper();
    return ProviderUnderTest(
      PegarouteExchangeProvider(
        description: ExchangeProviderDescription.pegaroute,
        routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
        proxyWrapper: mock,
        apiKey: pegarouteTestApiKey,
      ),
      mock,
    );
  },
  from: CryptoCurrency.btc,
  to: CryptoCurrency.eth,
  depositAmount: Money.parse("2", CryptoCurrency.btc),
  payoutAmount: Money.parse("500", CryptoCurrency.eth),
  isFixedRate: false,
  expectedLimitsMin: Money.parse("0.001", CryptoCurrency.btc),
  expectedLimitsMax: null,
  expectedRateQuote: Money.parse("250", CryptoCurrency.eth),
  expectedRateLimitsMin: Money.parse("0.001", CryptoCurrency.btc),
  expectedRateLimitsMax: null,
  expectedCreatedTrade: ExpectedTrade(
    id: pegarouteSwapId,
    state: TradeState.created,
    depositAmount: Money.parse("2", CryptoCurrency.btc),
    payoutAmount: Money.parse("500", CryptoCurrency.eth),
    fundingAddress: pegarouteDepositAddress,
    payoutAddress: "payout-address",
    refundAddress: "refund-address",
    createdAtIsNow: true,
  ),
  tradeId: pegarouteSwapId,
  expectedFoundTrade: ExpectedTrade(
    id: pegarouteSwapId,
    state: TradeState.completed,
    depositAmount: Money.parse("2", CryptoCurrency.btc),
    payoutAmount: Money.parse("500", CryptoCurrency.eth),
    fundingAddress: "",
    payoutAddress: "",
    refundAddress: "",
    txId: pegarouteSourceTxHash,
    outputTransaction: pegaroutePayoutTxHash,
    isRefund: false,
  ),
  unknownTradeIdThrows: isA<Exception>(),
);
