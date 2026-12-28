import "dart:convert";

import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _refundAddress = "1nc1nerator11111111111111111111111111111111";
const _solanaVault = "1nc1nerator11111111111111111111111111111111";
const _evmRouter = "0x1111111111111111111111111111111111111111";
const _psbtHex = "70736274ff010200";

class _FakeWallet extends Fake implements WalletBase {
  @override
  bool get isHardwareWallet => false;

  @override
  WalletType get type => WalletType.solana;

  @override
  CryptoCurrency get currency => CryptoCurrency.sol;
}

PegarouteExchangeProvider _provider(MockProxyWrapper mock) => PegarouteExchangeProvider(
  description: ExchangeProviderDescription.pegaroute,
  routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

String _quote({
  String provider = "instaswap",
  String inputAmount = "2",
  List<Map<String, dynamic>>? warnings,
}) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": warnings == null
      ? [
          {
            "provider": provider,
            "providerType": "api-provider",
            "expectedOutput": "500",
            "estimatedTimeSeconds": 120,
            "inputAmount": inputAmount,
            "minAmount": "0.001",
            "memo": null,
            "inboundAddress": pegarouteDepositAddress,
          },
        ]
      : [],
  "warnings": warnings ?? [],
});

String _swap(Map<String, dynamic> execution, {String provider = "instaswap"}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {"provider": provider, "expectedOutput": "500", "estimatedTimeSeconds": 120},
  "execution": execution,
  "provider": {"name": provider, "referenceId": null, "details": null},
});

Map<String, dynamic> _solanaDepositExecution({String? memo}) => {
  "family": "solana",
  "mode": "deposit-transfer",
  "to": _solanaVault,
  "amount": {"display": "2", "baseUnits": "2000000000"},
  "memo": memo,
};

MockProxyWrapper _mock(
  Map<String, dynamic> execution, {
  String provider = "instaswap",
  List<Map<String, dynamic>>? quoteWarnings,
}) => PegarouteMockProxyWrapper(
  onRoute: (request) {
    if (request.method == "GET" && request.path == "/quote") {
      return MockResponse(_quote(provider: provider, warnings: quoteWarnings));
    }
    if (request.method == "POST" && request.path == "/swap") {
      return MockResponse(_swap(execution, provider: provider));
    }
    return null;
  },
);

TradeRequest _tradeRequest({
  CryptoCurrency from = CryptoCurrency.sol,
  String refundAddress = _refundAddress,
  bool isExternalSend = false,
}) => TradeRequest(
  refundAddress: refundAddress,
  payoutAddress: "payout-address",
  depositAmount: Money.parse("2", from),
  payoutAmount: Money.parse("500", CryptoCurrency.eth),
  isFixedRate: false,
  isExternalSend: isExternalSend,
);

void main() {
  test("DEPOSIT sends fundingType=DEPOSIT and refundAddress on quote and swap without senderAddress", () async {
    final mock = _mock(_solanaDepositExecution(memo: "tag-123"));
    final provider = _provider(mock);
    final rateRequest = FloatingRateRequest(
      depositAmount: Money.parse("2", CryptoCurrency.sol),
      payoutCurrency: CryptoCurrency.eth,
      isExternalSend: true,
      refundAddress: _refundAddress,
    );

    await provider.fetchRate(rateRequest);
    final trade = await provider.createTrade(
      request: _tradeRequest(isExternalSend: true),
    ) as PegarouteTrade;

    final quote = mock.requestsTo("/quote").single;
    expect(quote.query["fundingType"], "DEPOSIT");
    expect(quote.query["refundAddress"], _refundAddress);
    expect(quote.query.containsKey("senderAddress"), isFalse);

    final swap = mock.requestsTo("/swap").single;
    expect(swap.query["fundingType"], "DEPOSIT");
    final body = jsonDecode(swap.body!) as Map<String, dynamic>;
    expect(body["refundAddress"], _refundAddress);
    expect(body.containsKey("senderAddress"), isFalse);

    expect(trade.fundingAddress, _solanaVault);
    expect(trade.extraId, "tag-123");
    expect(trade.memo, "tag-123");
    expect(trade.isExternalSend, isTrue);
  });

  test("WALLET still sends fundingType=WALLET and senderAddress", () async {
    final mock = _mock(_solanaDepositExecution());
    final provider = _provider(mock);
    final rateRequest = FloatingRateRequest(
      depositAmount: Money.parse("2", CryptoCurrency.sol),
      payoutCurrency: CryptoCurrency.eth,
    );

    await provider.fetchRate(rateRequest);
    await provider.createTrade(request: _tradeRequest(refundAddress: "refund-address"));

    final quote = mock.requestsTo("/quote").single;
    expect(quote.query["fundingType"], "WALLET");
    expect(quote.query.containsKey("refundAddress"), isFalse);

    final swap = mock.requestsTo("/swap").single;
    expect(swap.query["fundingType"], "WALLET");
    final body = jsonDecode(swap.body!) as Map<String, dynamic>;
    expect(body["senderAddress"], "refund-address");
    expect(body.containsKey("refundAddress"), isFalse);
  });

  test("DEPOSIT rejects signing shapes", () async {
    final cases = <({CryptoCurrency from, Map<String, dynamic> execution})>[
      (
        from: CryptoCurrency.eth,
        execution: {
          "family": "evm",
          "mode": "contract-call",
          "chainId": 1,
          "to": _evmRouter,
          "data": "0x1234",
          "value": {"display": "2", "baseUnits": "2000000000000000000"},
          "gasLimit": null,
          "memo": null,
          "approval": null,
          "transferAmount": null,
        },
      ),
      (
        from: CryptoCurrency.eth,
        execution: {
          "family": "evm",
          "mode": "native-transfer",
          "chainId": 1,
          "to": _evmRouter,
          "data": null,
          "value": {"display": "2", "baseUnits": "2000000000000000000"},
          "gasLimit": null,
          "memo": null,
          "approval": {
            "spender": _evmRouter,
            "tokenAddress": _evmRouter,
            "amount": {"display": "2", "baseUnits": "2000000"},
          },
          "transferAmount": null,
        },
      ),
      (
        from: CryptoCurrency.btc,
        execution: {
          "family": "utxo",
          "mode": "serialized-tx",
          "to": pegarouteDepositAddress,
          "amount": {"display": "2", "baseUnits": "200000000"},
          "memo": null,
          "serializedTransaction": _psbtHex,
        },
      ),
      (
        from: CryptoCurrency.btc,
        execution: {
          "family": "utxo",
          "mode": "payment-with-memo",
          "to": pegarouteDepositAddress,
          "amount": {"display": "2", "baseUnits": "200000000"},
          "memo": "=:ETH.ETH:0x1111111111111111111111111111111111111111",
          "gasRate": null,
        },
      ),
      (
        from: CryptoCurrency.sol,
        execution: {
          "family": "solana",
          "mode": "serialized-tx",
          "to": _solanaVault,
          "amount": {"display": "2", "baseUnits": "2000000000"},
          "memo": null,
          "serializedTransaction": "AQIDBA==",
        },
      ),
    ];

    for (final entry in cases) {
      final provider = _provider(_mock(entry.execution));
      await expectLater(
        provider.createTrade(
          request: _tradeRequest(from: entry.from, isExternalSend: true),
        ),
        throwsA(predicate((e) => e.toString().contains("external sends"))),
      );
    }
  });

  test("DEPOSIT rejects an empty refund address", () async {
    final mock = PegarouteMockProxyWrapper();
    final provider = _provider(mock);

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.sol),
          payoutCurrency: CryptoCurrency.eth,
          isExternalSend: true,
          refundAddress: "  ",
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("refund address"))),
    );
    await expectLater(
      provider.createTrade(request: _tradeRequest(refundAddress: "", isExternalSend: true)),
      throwsA(predicate((e) => e.toString().contains("refund address"))),
    );
    expect(mock.requestsTo("/quote"), isEmpty);
  });

  test("only FUNDING_TYPE_UNSUPPORTED warnings produce the standard no-route error", () async {
    final mock = _mock(
      _solanaDepositExecution(),
      quoteWarnings: [
        {
          "provider": "squid",
          "code": "FUNDING_TYPE_UNSUPPORTED",
          "message": "Provider squid cannot build a deposit-funded route",
          "userMessage": "This routing provider needs a signing wallet for this swap.",
        },
      ],
    );
    final provider = _provider(mock);

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("2", CryptoCurrency.sol),
          payoutCurrency: CryptoCurrency.eth,
          isExternalSend: true,
          refundAddress: _refundAddress,
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("No Pegaroute route"))),
    );
  });

  test("DEPOSIT trades cannot create transactions or register hashes", () async {
    final mock = _mock(_solanaDepositExecution(memo: "tag-123"));
    final provider = _provider(mock);
    final trade = await provider.createTrade(
      request: _tradeRequest(isExternalSend: true),
    ) as PegarouteTrade;

    await expectLater(
      provider.createTransaction(_FakeWallet(), trade),
      throwsA(predicate((e) => e.toString().contains("external sends"))),
    );
    await expectLater(
      provider.registerTransaction(trade, "0xhash"),
      throwsA(predicate((e) => e.toString().contains("external sends"))),
    );
    expect(mock.requestsTo("/swap/$pegarouteSwapId/txhash"), isEmpty);
  });

  test("Pegaroute supports external sends", () {
    expect(_provider(PegarouteMockProxyWrapper()).supportsExternalSend, isTrue);
  });
}
