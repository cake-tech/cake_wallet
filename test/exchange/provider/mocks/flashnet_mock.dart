import "dart:convert";

import "package:cake_wallet/exchange/exchange_exceptions.dart";
import "package:cake_wallet/exchange/provider/flashnet/flashnet_exchange_provider.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";

import "../exchange_provider_suite.dart";
import "../mock_proxy_wrapper.dart";
import "canned_responses.dart";

class FlashnetMockProxyWrapper extends MockProxyWrapper {
  FlashnetMockProxyWrapper({required this.exactOut});

  final bool exactOut;

  String get _amountMode => exactOut ? "exact_out" : "exact_in";

  String get _quoteId => exactOut ? flashnetFixedQuoteId : flashnetQuoteId;

  @override
  MockResponse? route(MockRequest request) {
    if (request.method == "GET" && request.path == "/v1/orchestration/limits") {
      return MockResponse(flashnetLimits);
    }

    if (request.method == "GET" &&
        request.path == "/v1/orchestration/estimate" &&
        request.query["amountMode"] == _amountMode) {
      return MockResponse(exactOut ? flashnetEstimateExactOut : flashnetEstimate);
    }

    if (request.method == "POST" &&
        request.path == "/v1/orchestration/quote" &&
        (jsonDecode(request.body!) as Map<String, dynamic>)["amountMode"] == _amountMode) {
      return MockResponse(exactOut ? flashnetQuoteExactOut : flashnetQuote);
    }

    if (request.method == "GET" && request.path == "/v1/orchestration/status") {
      return request.query["quoteId"] == _quoteId
          ? const MockResponse(flashnetStatus)
          : const MockResponse(flashnetReadTokenRequired, statusCode: 403);
    }

    return null;
  }
}

ExpectedTrade _createdTrade(String quoteId) => ExpectedTrade(
  id: quoteId,
  state: TradeState.created,
  depositAmount: Money.parse("0.002", CryptoCurrency.btc),
  payoutAmount: Money.parse("120", CryptoCurrency.usdcsol),
  fundingAddress: flashnetDepositAddress,
  payoutAddress: "payout-address",
  refundAddress: "refund-address",
  password: flashnetQuoteReadToken,
  createdAtIsNow: true,
  expiredAt: DateTime.parse(flashnetExpiresAt),
);

ExpectedTrade _foundTrade(String quoteId) => ExpectedTrade(
  id: quoteId,
  state: TradeState.completed,
  depositAmount: Money.parse("0.002", CryptoCurrency.btc),
  payoutAmount: Money.parse("120", CryptoCurrency.usdcsol),
  fundingAddress: flashnetDepositAddress,
  payoutAddress: "",
  refundAddress: "",
  txId: flashnetSourceTxHash,
  outputTransaction: flashnetDestinationTxHash,
  providerId: flashnetOrderId,
  isRefund: false,
);

ProviderScenario flashnetScenario() => ProviderScenario(
  title: "Flashnet",
  build: () {
    final mock = FlashnetMockProxyWrapper(exactOut: false);
    return ProviderUnderTest(FlashnetExchangeProvider(proxyWrapper: mock), mock);
  },
  from: CryptoCurrency.btc,
  to: CryptoCurrency.usdcsol,
  depositAmount: Money.parse("0.002", CryptoCurrency.btc),
  payoutAmount: Money.parse("120", CryptoCurrency.usdcsol),
  isFixedRate: false,
  expectedLimitsMin: Money.parse("0.0001", CryptoCurrency.btc),
  expectedLimitsMax: Money.parse("1", CryptoCurrency.btc),
  expectedRateQuote: Money.parse("60000", CryptoCurrency.usdcsol),
  expectedRateLimitsMin: Money.parse("0.0001", CryptoCurrency.btc),
  expectedRateLimitsMax: Money.parse("1", CryptoCurrency.btc),
  expectedCreatedTrade: _createdTrade(flashnetQuoteId),
  tradeId: flashnetQuoteId,
  expectedFoundTrade: _foundTrade(flashnetQuoteId),
  unknownTradeIdThrows: isA<TradeNotFoundException>(),
);

ProviderScenario flashnetFixedScenario() => ProviderScenario(
  title: "Flashnet fixed rate",
  build: () {
    final mock = FlashnetMockProxyWrapper(exactOut: true);
    return ProviderUnderTest(FlashnetExchangeProvider(proxyWrapper: mock), mock);
  },
  from: CryptoCurrency.btc,
  to: CryptoCurrency.usdcsol,
  depositAmount: Money.parse("0.002", CryptoCurrency.btc),
  payoutAmount: Money.parse("120", CryptoCurrency.usdcsol),
  isFixedRate: true,
  expectedLimitsMin: null,
  expectedLimitsMax: null,
  expectedRateQuote: Money.parse("60000", CryptoCurrency.usdcsol),
  expectedRateLimitsMin: null,
  expectedRateLimitsMax: null,
  expectedCreatedTrade: _createdTrade(flashnetFixedQuoteId),
  tradeId: flashnetFixedQuoteId,
  expectedFoundTrade: _foundTrade(flashnetFixedQuoteId),
  unknownTradeIdThrows: isA<TradeNotFoundException>(),
);
