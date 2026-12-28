import "dart:convert";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/new-ui/services/transaction_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/send/output.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/coin_control/coin_control_wallet.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/sync_status.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _depositAddress = "0x1111111111111111111111111111111111111111";
final _xmrAddress = "4${"A" * 94}";

final _usdt = Erc20Token(
  name: "Tether USD",
  symbol: "USDT",
  contractAddress: "0xdAC17F958D2ee523a2206206994597C13D831ec7",
  decimal: 6,
  tag: "ETH",
);

class _Settings extends Fake implements SettingsStore {
  _Settings({Map<String, bool>? states}) : _states = ObservableMap.of(states ?? {});

  final ObservableMap<String, bool> _states;

  @override
  TransactionPriority? getPriority(WalletType walletType, {int? chainId}) =>
      EVMChainTransactionPriority.medium;

  @override
  int get customBitcoinFeeRate => 7;

  @override
  ObservableMap<String, bool> get pegarouteProviderStates => _states;

  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;
}

class _FakeFiatConversionStore extends Fake implements FiatConversionStore {}

class _FakePendingTransaction extends Fake implements PendingTransaction {}

class _FakeBalance extends Balance {
  _FakeBalance(Money available) : super(available, Money.zero(available.currency));
}

class _FakeWallet extends Fake implements WalletBase {
  _FakeWallet({
    required this.type,
    required this.currency,
    required Map<CryptoCurrency, Balance> balances,
    this.chainId,
  }) : balance = ObservableMap.of(balances);

  @override
  final WalletType type;

  @override
  final CryptoCurrency currency;

  @override
  final ObservableMap<CryptoCurrency, Balance> balance;

  @override
  final int? chainId;

  @override
  SyncStatus get syncStatus => const NotConnectedSyncStatus();

  @override
  bool get isHardwareWallet => false;

  @override
  Future<void> updateEstimatedFeesParams(TransactionPriority? priority) async {}
}

class _TrackingWallet extends _FakeWallet {
  _TrackingWallet({
    required super.type,
    required super.currency,
    required super.balances,
    super.chainId,
  });

  int feeUpdates = 0;
  int feeEstimates = 0;

  @override
  Future<void> updateEstimatedFeesParams(TransactionPriority? priority) async {
    feeUpdates++;
  }

  @override
  Future<int> calculateEstimatedFee(
    TransactionPriority priority,
    int? amount, {
    CoinSelection selection = const AllCoinSelection(),
  }) async {
    feeEstimates++;
    return 0;
  }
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
}

class _FakeAppStore extends Fake implements AppStore {
  _FakeAppStore(this.wallet, {Map<String, bool>? states})
      : settingsStore = _Settings(states: states);

  @override
  final WalletBase? wallet;

  @override
  final SettingsStore settingsStore;
}

class _FakeTransactionService extends Fake implements TransactionService {
  _FakeTransactionService({this.fail = false});

  final bool fail;
  List<Output>? outputs;
  UnspentCoinType? coinTypeToSpendFrom;
  CoinSelection? coinSelection;

  @override
  Future<PendingTransaction> createTransaction(
    List<Output> outputs, {
    required UnspentCoinType coinTypeToSpendFrom,
    CoinSelection coinSelection = const AllCoinSelection(),
  }) async {
    this.outputs = outputs;
    this.coinTypeToSpendFrom = coinTypeToSpendFrom;
    this.coinSelection = coinSelection;
    if (fail) {
      throw StateError("insufficient funds");
    }
    return _FakePendingTransaction();
  }
}

class _FakeEvm extends Fake implements EVM {
  _FakeEvm(this.fee);

  String? fee;

  @override
  String? getEVMNativeEstimatedFee(WalletBase wallet) => fee;
}

String _quote({
  required String inputAmount,
  required String expectedOutput,
  String provider = "instaswap",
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
      "inboundAddress": _depositAddress,
    },
  ],
  "warnings": [],
});

String _noRouteQuote(List<Map<String, dynamic>> warnings) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [],
  "warnings": warnings,
});

Map<String, dynamic> _warning(
  String provider,
  String code,
  String userMessage, {
  String message = "provider message",
  Map<String, dynamic>? details,
}) => {
  "provider": provider,
  "code": code,
  "message": message,
  "userMessage": userMessage,
  "details": ?details,
};

String _swap({
  required List<Map<String, dynamic>> execution,
  required String expectedOutput,
}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {"provider": "instaswap", "expectedOutput": expectedOutput, "estimatedTimeSeconds": 120},
  "execution": execution.single,
  "provider": {"name": "instaswap", "referenceId": null, "details": null},
});

Map<String, dynamic> _tokenExecution(String amount, String baseUnits) => {
  "family": "evm",
  "mode": "erc20-transfer",
  "chainId": 1,
  "to": _depositAddress,
  "data": null,
  "value": null,
  "gasLimit": null,
  "memo": null,
  "approval": null,
  "transferAmount": {"display": amount, "baseUnits": baseUnits},
};

Map<String, dynamic> _evmNativeExecution(String amount, String baseUnits) => {
  "family": "evm",
  "mode": "native-transfer",
  "chainId": 1,
  "to": _depositAddress,
  "data": null,
  "value": {"display": amount, "baseUnits": baseUnits},
  "gasLimit": null,
  "memo": null,
  "approval": null,
  "transferAmount": null,
};

Map<String, dynamic> _xmrExecution(String amount, String baseUnits) => {
  "family": "other",
  "mode": "deposit-transfer",
  "chain": "XMR",
  "to": _xmrAddress,
  "amount": {"display": amount, "baseUnits": baseUnits},
  "memo": null,
};

PegarouteExchangeProvider _provider({
  required MockProxyWrapper mock,
  required _FakeAppStore appStore,
  TransactionService? transactionService,
}) => PegarouteExchangeProvider(
  description: ExchangeProviderDescription.pegaroute,
  routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
  settingsStore: appStore.settingsStore,
  transactionService: transactionService,
  appStore: appStore,
  fiatConversionStore: _FakeFiatConversionStore(),
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

TradeRequest _request(
  Money deposit, {
  CryptoCurrency to = CryptoCurrency.btc,
  String refundAddress = "refund-address",
  bool isExternalSend = false,
  bool isSwapAll = false,
}) => TradeRequest(
  refundAddress: refundAddress,
  payoutAddress: "payout-address",
  depositAmount: deposit,
  payoutAmount: Money.parse("0.5", to),
  isFixedRate: false,
  isExternalSend: isExternalSend,
  isSwapAll: isSwapAll,
);

void main() {
  late EVM? realEvm;

  setUp(() => realEvm = evm);
  tearDown(() => evm = realEvm);

  test("both Pegaroute entries support swap-all", () {
    expect(ExchangeProviderDescription.pegaroute.supportsSwapAll, isTrue);
    expect(ExchangeProviderDescription.pegarouteCex.supportsSwapAll, isTrue);
  });

  test("quotes and builds an exact transaction for the full token balance", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(inputAmount: "25.5", expectedOutput: "0.5"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(
            _swap(
              execution: [_tokenExecution("25.5", "25500000")],
              expectedOutput: "0.5",
            ),
          );
        }
        return null;
      },
    );
    final wallet = _FakeWallet(
      type: WalletType.ethereum,
      currency: CryptoCurrency.eth,
      chainId: 1,
      balances: {_usdt: _FakeBalance(Money.parse("25.5", _usdt))},
    );
    final service = _FakeTransactionService();
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(wallet),
      transactionService: service,
    );
    final trade = await provider.createTrade(
      request: _request(Money.parse("25.5", _usdt), isSwapAll: true),
    ) as PegarouteTrade;

    expect(mock.requestsTo("/quote").single.query["amount"], "25.5");
    expect((jsonDecode(mock.requestsTo("/swap").single.body!) as Map)["amount"], "25.5");
    expect(trade.depositAmount, Money.parse("25.5", _usdt));

    final selection = SpecificCoinSelection(["coin-1"]);
    final pending = await provider.createTransaction(
      _FakeWallet(
        type: WalletType.ethereum,
        currency: CryptoCurrency.eth,
        chainId: 1,
        balances: const {},
      ),
      trade,
      coinSelection: selection,
    );

    expect(pending, isNotNull);
    final output = service.outputs!.single;
    expect(output.address, _depositAddress);
    expect(output.cryptoAmountMoney, Money.parse("25.5", _usdt));
    expect(output.sendAll, isFalse);
    expect(service.coinTypeToSpendFrom, UnspentCoinType.nonMweb);
    expect(service.coinSelection, same(selection));
  });

  test("caps a swap-all request to the EVM native safe maximum", () async {
    evm = _FakeEvm("1000000000000000"); // 0.001 ETH
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(inputAmount: "1.99868", expectedOutput: "0.5"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(
            _swap(
              execution: [_evmNativeExecution("1.99868", "1998680000000000000")],
              expectedOutput: "0.5",
            ),
          );
        }
        return null;
      },
    );
    final wallet = _FakeWallet(
      type: WalletType.ethereum,
      currency: CryptoCurrency.eth,
      chainId: 1,
      balances: {
        CryptoCurrency.eth: _FakeBalance(Money.parse("2", CryptoCurrency.eth)),
      },
    );
    final service = _FakeTransactionService();
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(wallet),
      transactionService: service,
    );

    await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("2", CryptoCurrency.eth),
        payoutCurrency: CryptoCurrency.btc,
        isSwapAll: true,
      ),
    );
    final trade = await provider.createTrade(
      request: _request(Money.parse("2", CryptoCurrency.eth), isSwapAll: true),
    ) as PegarouteTrade;

    expect(mock.requestsTo("/quote"), hasLength(1));
    expect(mock.requestsTo("/quote").single.query["amount"], "1.99868");
    expect((jsonDecode(mock.requestsTo("/swap").single.body!) as Map)["amount"], "1.99868");
    expect(trade.depositAmount, Money.parse("1.99868", CryptoCurrency.eth));

    await provider.createTransaction(wallet, trade);

    final output = service.outputs!.single;
    expect(output.cryptoAmountMoney, trade.depositAmount);
    expect(output.sendAll, isFalse);
  });

  test("rejects a full-balance request for families without swap-all", () async {
    for (final entry in [
      (CryptoCurrency.xmr, WalletType.monero),
      (CryptoCurrency.sol, WalletType.solana),
      (CryptoCurrency.trx, WalletType.tron),
      (CryptoCurrency.zec, WalletType.zcash),
    ]) {
      final mock = PegarouteMockProxyWrapper();
      final wallet = _FakeWallet(
        type: entry.$2,
        currency: entry.$1,
        balances: {entry.$1: _FakeBalance(Money.parse("1", entry.$1))},
      );
      final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

      await expectLater(
        provider.fetchRate(
          FloatingRateRequest(
            depositAmount: Money.parse("1", entry.$1),
            payoutCurrency: CryptoCurrency.btc,
            isSwapAll: true,
          ),
        ),
        throwsA(predicate((e) => e.toString().contains("Refresh the quote"))),
      );
      await expectLater(
        provider.createTrade(request: _request(Money.parse("1", entry.$1), isSwapAll: true)),
        throwsA(predicate((e) => e.toString().contains("Refresh the quote"))),
      );
      expect(mock.requests, isEmpty);
    }
  });

  test("still quotes a below-balance XMR amount", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(inputAmount: "0.5", expectedOutput: "0.5"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(
            _swap(
              execution: [_xmrExecution("0.5", "500000000000")],
              expectedOutput: "0.5",
            ),
          );
        }
        return null;
      },
    );
    final wallet = _FakeWallet(
      type: WalletType.monero,
      currency: CryptoCurrency.xmr,
      balances: {
        CryptoCurrency.xmr: _FakeBalance(Money.parse("1", CryptoCurrency.xmr)),
      },
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    final trade = await provider.createTrade(
      request: _request(Money.parse("0.5", CryptoCurrency.xmr)),
    ) as PegarouteTrade;

    expect(trade.depositAmount, Money.parse("0.5", CryptoCurrency.xmr));
    expect(mock.requestsTo("/quote").single.query["amount"], "0.5");
  });

  test("external sends above the Cake wallet balance are not capped or rejected", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(inputAmount: "5", expectedOutput: "0.5"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(
            _swap(
              execution: [_xmrExecution("5", "5000000000000")],
              expectedOutput: "0.5",
            ),
          );
        }
        return null;
      },
    );
    final wallet = _FakeWallet(
      type: WalletType.monero,
      currency: CryptoCurrency.xmr,
      balances: {
        CryptoCurrency.xmr: _FakeBalance(Money.parse("1", CryptoCurrency.xmr)),
      },
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("5", CryptoCurrency.xmr),
        payoutCurrency: CryptoCurrency.btc,
        isExternalSend: true,
        refundAddress: "refund-address",
      ),
    );
    final trade = await provider.createTrade(
      request: _request(
        Money.parse("5", CryptoCurrency.xmr),
        isExternalSend: true,
      ),
    ) as PegarouteTrade;

    final quote = mock.requestsTo("/quote").single;
    expect(quote.query["amount"], "5");
    expect(quote.query["fundingType"], "DEPOSIT");
    expect(quote.query["refundAddress"], "refund-address");
    final swap = mock.requestsTo("/swap").single;
    expect(swap.query["fundingType"], "DEPOSIT");
    final body = jsonDecode(swap.body!) as Map<String, dynamic>;
    expect(body["amount"], "5");
    expect(body["refundAddress"], "refund-address");
    expect(body.containsKey("senderAddress"), isFalse);
    expect(trade.depositAmount, Money.parse("5", CryptoCurrency.xmr));
  });

  test("a small UTXO request skips the send-all fee estimate", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(inputAmount: "0.5", expectedOutput: "500"))
          : null,
    );
    final wallet = _FakeUtxoWallet(
      balances: {
        CryptoCurrency.btc: _FakeBalance(Money.parse("1", CryptoCurrency.btc)),
      },
      estimate: Money.parse("0.9999", CryptoCurrency.btc),
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("0.5", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.eth,
        isSwapAll: true,
      ),
    );

    expect(wallet.estimateCalls, 0);
    expect(mock.requestsTo("/quote").single.query["amount"], "0.5");
  });

  test("a near-maximum UTXO request still estimates and caps", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(inputAmount: "0.99988", expectedOutput: "500"))
          : null,
    );
    final wallet = _FakeUtxoWallet(
      balances: {
        CryptoCurrency.btc: _FakeBalance(Money.parse("1", CryptoCurrency.btc)),
      },
      estimate: Money.parse("0.9999", CryptoCurrency.btc),
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("0.9999", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.eth,
        isSwapAll: true,
      ),
    );

    expect(wallet.estimateCalls, 1);
    expect(mock.requestsTo("/quote").single.query["amount"], "0.99988");
  });

  test("an exact-build failure tells the user to refresh the quote", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(inputAmount: "25.5", expectedOutput: "0.5"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(
            _swap(
              execution: [_tokenExecution("25.5", "25500000")],
              expectedOutput: "0.5",
            ),
          );
        }
        return null;
      },
    );
    final wallet = _FakeWallet(
      type: WalletType.ethereum,
      currency: CryptoCurrency.eth,
      chainId: 1,
      balances: {_usdt: _FakeBalance(Money.parse("25.5", _usdt))},
    );
    final service = _FakeTransactionService(fail: true);
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(wallet),
      transactionService: service,
    );
    final trade = await provider.createTrade(
      request: _request(Money.parse("25.5", _usdt), isSwapAll: true),
    ) as PegarouteTrade;

    await expectLater(
      provider.createTransaction(wallet, trade),
      throwsA(predicate((e) => e.toString().contains("Refresh the quote"))),
    );
    expect(service.outputs!.single.sendAll, isFalse);
  });

  test("quotes the requested amount unchanged when swap-all is off", () async {
    evm = _FakeEvm("1000000000000000"); // 0.001 ETH
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(inputAmount: "0.1", expectedOutput: "0.5"))
          : null,
    );
    final wallet = _TrackingWallet(
      type: WalletType.ethereum,
      currency: CryptoCurrency.eth,
      chainId: 1,
      balances: {
        CryptoCurrency.eth: _FakeBalance(Money.parse("0.0015", CryptoCurrency.eth)),
      },
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("0.1", CryptoCurrency.eth),
        payoutCurrency: CryptoCurrency.xmr,
      ),
    );

    expect(mock.requestsTo("/quote").single.query["amount"], "0.1");
    expect(wallet.feeUpdates, 0);
    expect(wallet.feeEstimates, 0);
  });

  test("createTrade without swap-all rejects an unfundable amount before POST /swap", () async {
    evm = _FakeEvm("1000000000000000"); // 0.001 ETH
    final mock = PegarouteMockProxyWrapper();
    final wallet = _TrackingWallet(
      type: WalletType.ethereum,
      currency: CryptoCurrency.eth,
      chainId: 1,
      balances: {
        CryptoCurrency.eth: _FakeBalance(Money.parse("0.0015", CryptoCurrency.eth)),
      },
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    await expectLater(
      provider.createTrade(
        request: _request(Money.parse("0.1", CryptoCurrency.eth)),
      ),
      throwsA(predicate((e) => e.toString().contains("can fund"))),
    );
    expect(mock.requestsTo("/quote"), isEmpty);
    expect(mock.requestsTo("/swap"), isEmpty);
  });

  test("createTrade without swap-all does not cap a fundable amount", () async {
    evm = _FakeEvm("1000000000000000"); // 0.001 ETH
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(inputAmount: "0.1", expectedOutput: "0.5"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(
            _swap(
              execution: [_evmNativeExecution("0.1", "100000000000000000")],
              expectedOutput: "0.5",
            ),
          );
        }
        return null;
      },
    );
    final wallet = _TrackingWallet(
      type: WalletType.ethereum,
      currency: CryptoCurrency.eth,
      chainId: 1,
      balances: {
        CryptoCurrency.eth: _FakeBalance(Money.parse("1", CryptoCurrency.eth)),
      },
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    final trade = await provider.createTrade(
      request: _request(Money.parse("0.1", CryptoCurrency.eth)),
    ) as PegarouteTrade;

    expect(mock.requestsTo("/quote").single.query["amount"], "0.1");
    expect(
      (jsonDecode(mock.requestsTo("/swap").single.body!) as Map)["amount"],
      "0.1",
    );
    expect(trade.depositAmount, Money.parse("0.1", CryptoCurrency.eth));
  });

  test("createTrade without swap-all accepts the full token balance", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(inputAmount: "25", expectedOutput: "0.5"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(
            _swap(
              execution: [_tokenExecution("25", "25000000")],
              expectedOutput: "0.5",
            ),
          );
        }
        return null;
      },
    );
    final wallet = _TrackingWallet(
      type: WalletType.ethereum,
      currency: CryptoCurrency.eth,
      chainId: 1,
      balances: {_usdt: _FakeBalance(Money.parse("25", _usdt))},
    );
    final provider = _provider(mock: mock, appStore: _FakeAppStore(wallet));

    final trade = await provider.createTrade(
      request: _request(Money.parse("25", _usdt)),
    ) as PegarouteTrade;

    expect(mock.requestsTo("/quote").single.query["amount"], "25");
    expect(
      (jsonDecode(mock.requestsTo("/swap").single.body!) as Map)["amount"],
      "25",
    );
    expect(trade.depositAmount, Money.parse("25", _usdt));
  });

  test("no-route surfaces AMOUNT_TOO_LOW over lower-precedence and outside warnings", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning("instaswap", "PROVIDER_UNAVAILABLE", "Instaswap is unavailable"),
                _warning("swapspace", "AMOUNT_TOO_LOW", "Outside entry minimum"),
                _warning("instaswap", "AMOUNT_TOO_LOW", "Amount is below the minimum."),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.ethereum,
          currency: CryptoCurrency.eth,
          chainId: 1,
          balances: {
            CryptoCurrency.eth: _FakeBalance(Money.parse("0.0015", CryptoCurrency.eth)),
          },
        ),
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.1", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.xmr,
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("Amount is below the minimum."))),
    );
  });

  test("no-route ignores warnings from providers outside this entry", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning("swapspace", "AMOUNT_TOO_LOW", "Outside entry minimum"),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.ethereum,
          currency: CryptoCurrency.eth,
          chainId: 1,
          balances: const {},
        ),
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.1", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.xmr,
        ),
      ),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains("No Pegaroute route for") &&
              !e.toString().contains("Outside entry minimum"),
        ),
      ),
    );
  });

  test("no-route uses only enabled provider warnings", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning(
                  "squid",
                  "INVALID_ADDRESS",
                  "Provide the sender address and the destination address to quote this pair on Squid.",
                ),
                _warning("maya", "CHAIN_HALTED", "Maya is halted"),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.ethereum,
          currency: CryptoCurrency.eth,
          chainId: 1,
          balances: const {},
        ),
        states: {
          "instaswap": false,
          "thorchain": false,
          "maya": true,
          "squid": false,
          "openocean": false,
        },
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.1", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.xmr,
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("Maya is halted"))),
    );
  });

  test("no-route never shows a disabled provider's higher-precedence warning", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning("instaswap", "AMOUNT_TOO_LOW", "Instaswap minimum"),
                _warning("thorchain", "PROVIDER_UNAVAILABLE", "ThorChain is unavailable"),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.ethereum,
          currency: CryptoCurrency.eth,
          chainId: 1,
          balances: const {},
        ),
        states: {
          "instaswap": false,
          "thorchain": true,
          "maya": false,
          "squid": false,
          "openocean": false,
        },
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.1", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.xmr,
        ),
      ),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains("ThorChain is unavailable") &&
              !e.toString().contains("Instaswap minimum"),
        ),
      ),
    );
  });

  test("fixed-rate no-route ignores warnings from non-fixed-rate providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning("instaswap", "AMOUNT_TOO_LOW", "Instaswap minimum"),
                _warning("squid", "PROVIDER_UNAVAILABLE", "Squid is unavailable"),
                _warning("maya", "CHAIN_HALTED", "Maya is halted"),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.bitcoin,
          currency: CryptoCurrency.btc,
          balances: const {},
        ),
        states: {
          "instaswap": true,
          "thorchain": true,
          "maya": true,
          "squid": true,
          "openocean": true,
        },
      ),
    );

    await expectLater(
      provider.fetchRate(
        FixedRateRequest(
          depositCurrency: CryptoCurrency.btc,
          payoutAmount: Money.parse("10", CryptoCurrency.eth),
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("Maya is halted"))),
    );
  });

  test("no-route falls back to the warning message when userMessage is empty", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning(
                  "instaswap",
                  "AMOUNT_TOO_LOW",
                  "",
                  message: "Provider raw minimum",
                ),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.ethereum,
          currency: CryptoCurrency.eth,
          chainId: 1,
          balances: const {},
        ),
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.1", CryptoCurrency.eth),
          payoutCurrency: CryptoCurrency.xmr,
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("Provider raw minimum"))),
    );
  });

  test("floating-rate no-route re-quotes at rounded-up AMOUNT_TOO_LOW minimum", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          if (request.query["amount"] == "20") {
            return MockResponse(
              _noRouteQuote([
                _warning(
                  "instaswap",
                  "AMOUNT_TOO_LOW",
                  "Amount is below the minimum.",
                  details: {"minAmount": "25.123456789", "token": "DOGE"},
                ),
              ]),
            );
          }
          return MockResponse(_quote(inputAmount: "25.12345679", expectedOutput: "0.5"));
        }
        return null;
      },
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.bitcoin,
          currency: CryptoCurrency.doge,
          balances: const {},
        ),
      ),
    );

    final rate = await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("20", CryptoCurrency.doge),
        payoutCurrency: CryptoCurrency.bch,
      ),
    );

    expect(
      mock.requestsTo("/quote").map((request) => request.query["amount"]).toList(),
      ["20", "25.12345679"],
    );
    expect(rate.limits.min, Money.parse("25.12345679", CryptoCurrency.doge));
    expect(rate.limits.max, isNull);
  });

  test("floating-rate no-route re-quotes at the smallest minimum across providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          if (request.query["amount"] == "20") {
            return MockResponse(
              _noRouteQuote([
                _warning(
                  "instaswap",
                  "AMOUNT_TOO_LOW",
                  "Instaswap minimum",
                  details: {"minAmount": "30.000000001", "token": "DOGE"},
                ),
                _warning(
                  "thorchain",
                  "AMOUNT_TOO_LOW",
                  "ThorChain minimum",
                  details: {"minAmount": "25.5", "token": "DOGE"},
                ),
                _warning(
                  "maya",
                  "AMOUNT_TOO_LOW",
                  "Maya minimum",
                  details: {"minAmount": "40", "token": "DOGE"},
                ),
              ]),
            );
          }
          return MockResponse(_quote(inputAmount: "25.5", expectedOutput: "0.5"));
        }
        return null;
      },
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.bitcoin,
          currency: CryptoCurrency.doge,
          balances: const {},
        ),
      ),
    );

    final rate = await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("20", CryptoCurrency.doge),
        payoutCurrency: CryptoCurrency.bch,
      ),
    );

    expect(
      mock.requestsTo("/quote").map((request) => request.query["amount"]).toList(),
      ["20", "25.5"],
    );
    expect(rate.limits.min, Money.parse("25.5", CryptoCurrency.doge));
  });

  test("floating-rate no-route ignores minimums for the destination token", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning(
                  "instaswap",
                  "AMOUNT_TOO_LOW",
                  "Destination minimum",
                  details: {"minAmount": "25.5", "token": "BCH"},
                ),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.bitcoin,
          currency: CryptoCurrency.doge,
          balances: const {},
        ),
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("20", CryptoCurrency.doge),
          payoutCurrency: CryptoCurrency.bch,
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("Destination minimum"))),
    );
    expect(mock.requestsTo("/quote"), hasLength(1));
  });

  test("floating-rate SwapSpace above-max re-quotes at the truncated maximum", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          if (request.query["amount"] == "20") {
            return MockResponse(
              _noRouteQuote([
                _warning(
                  "swapspace",
                  "PROVIDER_REJECTED",
                  "Amount exceeds the maximum.",
                  details: {"maxAmount": "12.345678909", "token": "DOGE"},
                ),
              ]),
            );
          }
          return MockResponse(
            _quote(
              inputAmount: "12.3456789",
              expectedOutput: "0.5",
              provider: "swapspace",
            ),
          );
        }
        return null;
      },
    );
    final provider = PegarouteExchangeProvider(
      description: ExchangeProviderDescription.pegarouteCex,
      routeProviders: PegarouteExchangeProvider.cexRouteProviders,
      proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
    );

    final rate = await provider.fetchRate(
      FloatingRateRequest(
        depositAmount: Money.parse("20", CryptoCurrency.doge),
        payoutCurrency: CryptoCurrency.bch,
      ),
    );

    expect(
      mock.requestsTo("/quote").map((request) => request.query["amount"]).toList(),
      ["20", "12.3456789"],
    );
    expect(rate.limits.max, Money.parse("12.3456789", CryptoCurrency.doge));
  });

  test("re-quote with no route throws the original no-route message without another retry", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          if (request.query["amount"] == "20") {
            return MockResponse(
              _noRouteQuote([
                _warning(
                  "instaswap",
                  "AMOUNT_TOO_LOW",
                  "Original minimum",
                  details: {"minAmount": "25.5", "token": "DOGE"},
                ),
              ]),
            );
          }
          return MockResponse(
            _noRouteQuote([
              _warning(
                "instaswap",
                "AMOUNT_TOO_LOW",
                "Re-quote minimum",
                details: {"minAmount": "30", "token": "DOGE"},
              ),
            ]),
          );
        }
        return null;
      },
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.bitcoin,
          currency: CryptoCurrency.doge,
          balances: const {},
        ),
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("20", CryptoCurrency.doge),
          payoutCurrency: CryptoCurrency.bch,
        ),
      ),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains("Original minimum") &&
              !e.toString().contains("Re-quote minimum"),
        ),
      ),
    );
    expect(mock.requestsTo("/quote"), hasLength(2));
  });

  test("floating-rate no-route ignores a disabled provider's minimum warning", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning(
                  "instaswap",
                  "AMOUNT_TOO_LOW",
                  "Disabled minimum",
                  details: {"minAmount": "25.5", "token": "DOGE"},
                ),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.bitcoin,
          currency: CryptoCurrency.doge,
          balances: const {},
        ),
        states: {
          "instaswap": false,
          "thorchain": true,
          "maya": true,
          "squid": true,
          "openocean": true,
        },
      ),
    );

    await expectLater(
      provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("20", CryptoCurrency.doge),
          payoutCurrency: CryptoCurrency.bch,
        ),
      ),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains("No Pegaroute route") &&
              !e.toString().contains("Disabled minimum"),
        ),
      ),
    );
    expect(mock.requestsTo("/quote"), hasLength(1));
  });

  test("fixed-rate no-route does not re-quote at a minimum", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(
              _noRouteQuote([
                _warning(
                  "thorchain",
                  "AMOUNT_TOO_LOW",
                  "Fixed rate minimum",
                  details: {"minAmount": "25.5", "token": "DOGE"},
                ),
              ]),
            )
          : null,
    );
    final provider = _provider(
      mock: mock,
      appStore: _FakeAppStore(
        _FakeWallet(
          type: WalletType.bitcoin,
          currency: CryptoCurrency.doge,
          balances: const {},
        ),
      ),
    );

    await expectLater(
      provider.fetchRate(
        FixedRateRequest(
          depositCurrency: CryptoCurrency.doge,
          payoutAmount: Money.parse("10", CryptoCurrency.bch),
        ),
      ),
      throwsA(predicate((e) => e.toString().contains("Fixed rate minimum"))),
    );
    expect(mock.requestsTo("/quote"), hasLength(1));
  });
}
