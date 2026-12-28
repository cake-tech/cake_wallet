import "dart:convert";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/coin_control/coin_control_wallet.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/sync_status.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/unspent_transaction_output.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _btcDeposit = pegarouteDepositAddress;

class _Settings extends Fake implements SettingsStore {
  @override
  TransactionPriority? getPriority(WalletType walletType, {int? chainId}) =>
      EVMChainTransactionPriority.medium;

  @override
  int get customBitcoinFeeRate => 7;

  @override
  ObservableMap<String, bool> get pegarouteProviderStates => ObservableMap.of({});

  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;
}

class _FakeBalance extends Balance {
  _FakeBalance(Money available) : super(available, Money.zero(available.currency));
}

class _FakeWallet extends Fake implements WalletBase {
  _FakeWallet({
    required this.type,
    required this.currency,
    required Map<CryptoCurrency, Balance> balances,
  }) : balance = ObservableMap.of(balances);

  @override
  final WalletType type;

  @override
  final CryptoCurrency currency;

  @override
  final ObservableMap<CryptoCurrency, Balance> balance;

  @override
  int? get chainId => null;

  @override
  SyncStatus get syncStatus => const NotConnectedSyncStatus();

  @override
  bool get isHardwareWallet => false;

  @override
  Future<void> updateEstimatedFeesParams(TransactionPriority? priority) async {}
}

class _FakeUtxoWallet extends Fake implements WalletBase, CoinControlWallet {
  _FakeUtxoWallet({required Map<CryptoCurrency, Balance> balances, required this.estimate})
    : balance = ObservableMap.of(balances);

  @override
  final ObservableMap<CryptoCurrency, Balance> balance;

  final Money estimate;
  int estimateCalls = 0;

  @override
  WalletType get type => WalletType.bitcoin;

  @override
  CryptoCurrency get currency => CryptoCurrency.btc;

  @override
  int? get chainId => null;

  @override
  Future<Money> estimateSendAllAmount({
    required TransactionPriority priority,
    CoinSelection selection = const AllCoinSelection(),
    UnspentCoinType coinType = UnspentCoinType.any,
    int? customFeeRate,
  }) async {
    estimateCalls++;
    return estimate;
  }

  @override
  List<Unspent> get unspents => const [];

  @override
  Future<void> refreshUnspents() async {}
}

class _FakeAppStore extends Fake implements AppStore {
  _FakeAppStore(this.wallet) : settingsStore = _Settings();

  @override
  final WalletBase? wallet;

  @override
  final SettingsStore settingsStore;
}

PegarouteExchangeProvider _provider({
  required MockProxyWrapper mock,
  ExchangeProviderDescription description = ExchangeProviderDescription.pegarouteCex,
  AppStore? appStore,
}) => PegarouteExchangeProvider(
  description: description,
  routeProviders: description == ExchangeProviderDescription.pegarouteCex
      ? PegarouteExchangeProvider.cexRouteProviders
      : PegarouteExchangeProvider.decentralisedRouteProviders,
  settingsStore: appStore?.settingsStore,
  appStore: appStore,
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

Map<String, dynamic> _route({
  required String provider,
  required String inputAmount,
  required String expectedOutput,
}) => {
  "provider": provider,
  "providerType": "api-provider",
  "expectedOutput": expectedOutput,
  "estimatedTimeSeconds": 120,
  "inputAmount": inputAmount,
  "minAmount": null,
  "memo": null,
  "inboundAddress": "$provider-deposit",
};

String _quoteResponse({
  required List<Map<String, dynamic>> routes,
  List<Map<String, dynamic>> warnings = const [],
}) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": routes,
  "warnings": warnings,
});

String _swapResponse({
  required String provider,
  required Map<String, dynamic> execution,
  required String expectedOutput,
}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {
    "provider": provider,
    "expectedOutput": expectedOutput,
    "estimatedTimeSeconds": 120,
  },
  "execution": execution,
  "provider": {"name": provider, "referenceId": null, "details": null},
});

Map<String, dynamic> _btcExecution(String inputAmount) {
  final baseUnits = Money.parse(inputAmount, CryptoCurrency.btc).toStringWithPrecision(useBaseUnit: true);
  return {
    "family": "utxo",
    "mode": "payment-with-memo",
    "to": _btcDeposit,
    "amount": {"display": inputAmount, "baseUnits": baseUnits},
    "memo": null,
    "gasRate": null,
  };
}

FixedRateRequest _fixedRateRequest({
  CryptoCurrency from = CryptoCurrency.btc,
  CryptoCurrency to = CryptoCurrency.eth,
  String target = "10",
  bool isExternalSend = false,
  String? refundAddress,
}) => FixedRateRequest(
  depositCurrency: from,
  payoutAmount: Money.parse(target, to),
  isExternalSend: isExternalSend,
  refundAddress: refundAddress,
);

TradeRequest _fixedTradeRequest({
  CryptoCurrency from = CryptoCurrency.btc,
  CryptoCurrency to = CryptoCurrency.eth,
  String deposit = "0.5",
  String target = "10",
  bool isExternalSend = false,
  String refundAddress = "refund-address",
}) => TradeRequest(
  refundAddress: refundAddress,
  payoutAddress: "payout-address",
  depositAmount: Money.parse(deposit, from),
  payoutAmount: Money.parse(target, to),
  isFixedRate: true,
  isExternalSend: isExternalSend,
);

MockProxyWrapper _mock({
  required List<Map<String, dynamic>> routes,
  required Map<String, dynamic> execution,
  String provider = "swapspace",
  List<Map<String, dynamic>> warnings = const [],
}) => PegarouteMockProxyWrapper(
  onRoute: (request) {
    if (request.method == "GET" && request.path == "/quote") {
      return MockResponse(_quoteResponse(routes: routes, warnings: warnings));
    }
    if (request.method == "POST" && request.path == "/swap") {
      return MockResponse(
        _swapResponse(
          provider: provider,
          execution: execution,
          expectedOutput: routes.isEmpty ? "10" : routes.first["expectedOutput"] as String,
        ),
      );
    }
    return null;
  },
);

void main() {
  test("fixed-rate SwapSpace quote and swap send EXACT_OUTPUT parameters and use route input", () async {
    final mock = _mock(
      routes: [
        _route(provider: "swapspace", inputAmount: "0.5", expectedOutput: "10"),
      ],
      execution: _btcExecution("0.5"),
    );
    final provider = _provider(mock: mock);

    final rate = await provider.fetchRate(_fixedRateRequest());
    expect(rate.provider, ExchangeProviderDescription.pegarouteCex);
    expect(rate.rate.base, CryptoCurrency.btc);
    expect(rate.rate.quote, Money.parse("20", CryptoCurrency.eth));
    expect(rate.rate.convert(Money.parse("10", CryptoCurrency.eth)), Money.parse("0.5", CryptoCurrency.btc));

    final trade = await provider.createTrade(
      request: _fixedTradeRequest(deposit: "0.4"),
    ) as PegarouteTrade;
    expect(trade.depositAmount, Money.parse("0.5", CryptoCurrency.btc));
    expect(trade.payoutAmount, Money.parse("10", CryptoCurrency.eth));
    expect(trade.execution.amount!.baseUnits, BigInt.parse("50000000"));

    final quote = mock.requestsTo("/quote").single;
    expect(quote.query["swapDirection"], "EXACT_OUTPUT");
    expect(quote.query["amount"], "10");
    expect(quote.query["fundingType"], "WALLET");
    expect(quote.query["precisionHandling"], "FLOOR");

    final swap = mock.requestsTo("/swap").single;
    expect(swap.query["swapDirection"], "EXACT_OUTPUT");
    expect(swap.query["fundingType"], "WALLET");
    expect(swap.query["precisionHandling"], "FLOOR");
    final body = jsonDecode(swap.body!) as Map<String, dynamic>;
    expect(body["amount"], "10");
    expect(mock.requestsTo("/quote"), hasLength(1));
  });

  test("Instaswap and Squid fixed-rate routes are never selected", () async {
    final mock = _mock(
      routes: [
        _route(provider: "instaswap", inputAmount: "0.1", expectedOutput: "10"),
        _route(provider: "squid", inputAmount: "0.2", expectedOutput: "10"),
        _route(provider: "openocean", inputAmount: "0.4", expectedOutput: "10"),
      ],
      execution: _btcExecution("0.4"),
      provider: "openocean",
    );
    final provider = _provider(
      mock: mock,
      description: ExchangeProviderDescription.pegaroute,
    );

    final rate = await provider.fetchRate(_fixedRateRequest());
    expect(rate.rate.convert(Money.parse("10", CryptoCurrency.eth)), Money.parse("0.4", CryptoCurrency.btc));

    final onlyUnsupported = _provider(
      mock: _mock(
        routes: [
          _route(provider: "instaswap", inputAmount: "0.1", expectedOutput: "10"),
          _route(provider: "squid", inputAmount: "0.2", expectedOutput: "10"),
        ],
        execution: _btcExecution("0.1"),
        provider: "instaswap",
      ),
      description: ExchangeProviderDescription.pegaroute,
    );
    await expectLater(
      onlyUnsupported.fetchRate(_fixedRateRequest()),
      throwsA(predicate((e) => e.toString().contains("No Pegaroute route"))),
    );
  });

  test("fixed-rate execution amount must equal the route inputAmount", () async {
    final mock = _mock(
      routes: [
        _route(provider: "swapspace", inputAmount: "0.5", expectedOutput: "10"),
      ],
      execution: _btcExecution("0.4"),
    );
    final provider = _provider(mock: mock);

    await expectLater(
      provider.createTrade(request: _fixedTradeRequest(deposit: "0.4")),
      throwsA(predicate((e) => e.toString().contains("does not match"))),
    );
  });

  test("only SWAP_DIRECTION_UNSUPPORTED warnings produce the standard no-route error", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _quoteResponse(
                routes: [],
                warnings: [
                  {
                    "provider": "instaswap",
                    "code": "SWAP_DIRECTION_UNSUPPORTED",
                    "message": "Cannot quote exact output",
                    "userMessage": "This provider cannot aim at a fixed receive amount.",
                  },
                ],
              ),
            )
          : null,
    );
    final provider = _provider(mock: mock);

    await expectLater(
      provider.fetchRate(_fixedRateRequest()),
      throwsA(predicate((e) => e.toString().contains("No Pegaroute route"))),
    );
  });

  test("non-external fixed-rate trade rejects an unfundable route input before POST /swap", () async {
    final mock = _mock(
      routes: [
        _route(provider: "swapspace", inputAmount: "1.5", expectedOutput: "10"),
      ],
      execution: _btcExecution("1.5"),
    );
    final wallet = _FakeUtxoWallet(
      balances: {
        CryptoCurrency.btc: _FakeBalance(Money.parse("1", CryptoCurrency.btc)),
      },
      estimate: Money.parse("0.9999", CryptoCurrency.btc),
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    await expectLater(
      provider.createTrade(request: _fixedTradeRequest(deposit: "1.5")),
      throwsA(predicate((e) => e.toString().contains("can fund"))),
    );
    expect(mock.requestsTo("/swap"), isEmpty);
    expect(wallet.estimateCalls, 1);
  });

  test("fixed-rate target is not capped", () async {
    final mock = _mock(
      routes: [
        _route(provider: "swapspace", inputAmount: "0.5", expectedOutput: "2"),
      ],
      execution: _btcExecution("0.5"),
    );
    final wallet = _FakeUtxoWallet(
      balances: {
        CryptoCurrency.btc: _FakeBalance(Money.parse("1", CryptoCurrency.btc)),
        CryptoCurrency.ltc: _FakeBalance(Money.parse("1", CryptoCurrency.ltc)),
      },
      estimate: Money.parse("0.9999", CryptoCurrency.btc),
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    final rate = await provider.fetchRate(
      _fixedRateRequest(from: CryptoCurrency.btc, to: CryptoCurrency.ltc, target: "2"),
    );
    expect(rate.rate.convert(Money.parse("2", CryptoCurrency.ltc)), Money.parse("0.5", CryptoCurrency.btc));
    expect(mock.requestsTo("/quote").single.query["amount"], "2");

    final trade = await provider.createTrade(
      request: _fixedTradeRequest(
        from: CryptoCurrency.btc,
        to: CryptoCurrency.ltc,
        deposit: "0.5",
        target: "2",
      ),
    ) as PegarouteTrade;
    expect(trade.depositAmount, Money.parse("0.5", CryptoCurrency.btc));
    expect(trade.payoutAmount, Money.parse("2", CryptoCurrency.ltc));
    expect(
      (jsonDecode(mock.requestsTo("/swap").single.body!) as Map)["amount"],
      "2",
    );
  });

  test("external fixed-rate SwapSpace swap uses DEPOSIT and skips the wallet funding check", () async {
    final mock = _mock(
      routes: [
        _route(provider: "swapspace", inputAmount: "0.5", expectedOutput: "10"),
      ],
      execution: _btcExecution("0.5"),
    );
    final wallet = _FakeWallet(
      type: WalletType.bitcoin,
      currency: CryptoCurrency.btc,
      balances: {
        CryptoCurrency.btc: _FakeBalance(Money.zero(CryptoCurrency.btc)),
      },
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(
      _fixedRateRequest(isExternalSend: true, refundAddress: "refund-address"),
    );
    final trade = await provider.createTrade(
      request: _fixedTradeRequest(isExternalSend: true),
    ) as PegarouteTrade;

    expect(trade.depositAmount, Money.parse("0.5", CryptoCurrency.btc));
    expect(trade.payoutAmount, Money.parse("10", CryptoCurrency.eth));
    final quote = mock.requestsTo("/quote").single;
    expect(quote.query["fundingType"], "DEPOSIT");
    expect(quote.query["swapDirection"], "EXACT_OUTPUT");
    expect(quote.query["amount"], "10");
    expect(quote.query["refundAddress"], "refund-address");
    expect(quote.query.containsKey("senderAddress"), isFalse);

    final swap = mock.requestsTo("/swap").single;
    expect(swap.query["fundingType"], "DEPOSIT");
    expect(swap.query["swapDirection"], "EXACT_OUTPUT");
    final body = jsonDecode(swap.body!) as Map<String, dynamic>;
    expect(body["amount"], "10");
    expect(body["refundAddress"], "refund-address");
    expect(body.containsKey("senderAddress"), isFalse);
  });

  test("external fixed-rate rejects cleanly when no EXACT_OUTPUT+DEPOSIT route exists", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _quoteResponse(
                routes: [],
                warnings: [
                  {
                    "provider": "instaswap",
                    "code": "SWAP_DIRECTION_UNSUPPORTED",
                    "message": "Cannot quote exact output",
                    "userMessage": "This provider cannot aim at a fixed receive amount.",
                  },
                  {
                    "provider": "thorchain",
                    "code": "FUNDING_TYPE_UNSUPPORTED",
                    "message": "Cannot build deposit route",
                    "userMessage": "This provider needs a signing wallet.",
                  },
                ],
              ),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      description: ExchangeProviderDescription.pegaroute,
    );

    await expectLater(
      provider.fetchRate(
        _fixedRateRequest(isExternalSend: true, refundAddress: "refund-address"),
      ),
      throwsA(predicate((e) => e.toString().contains("No Pegaroute route"))),
    );
    await expectLater(
      provider.createTrade(
        request: _fixedTradeRequest(isExternalSend: true),
      ),
      throwsA(predicate((e) => e.toString().contains("No Pegaroute route"))),
    );
    expect(mock.requestsTo("/swap"), isEmpty);
  });
}
