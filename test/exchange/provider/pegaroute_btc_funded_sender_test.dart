import "dart:convert";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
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
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _btc = CryptoCurrency.btc;
const _eth = CryptoCurrency.eth;

String _address(int seed, {required BitcoinAddressType type}) {
  final pub = ECPrivate.fromBytes(List<int>.generate(32, (i) => (i + seed) % 255 + 1)).getPublic();
  final address = switch (type) {
    SegwitAddresType.p2wpkh => pub.toP2wpkhAddress(),
    SegwitAddresType.p2tr => pub.toTaprootAddress(),
    SegwitAddresType.p2wsh => pub.toP2wshAddress(),
    _ => pub.toP2pkhAddress(),
  };
  return address.toAddress(BitcoinNetwork.mainnet);
}

final _fresh = _address(1, type: SegwitAddresType.p2wpkh);
final _older = _address(2, type: SegwitAddresType.p2wpkh);
final _other = _address(3, type: SegwitAddresType.p2wpkh);
final _p2tr = _address(4, type: SegwitAddresType.p2tr);
final _p2wsh = _address(5, type: SegwitAddresType.p2wsh);
final _p2pkh = _address(6, type: P2pkhAddressType.p2pkh);
final _customRefund = _address(7, type: SegwitAddresType.p2wpkh);

class _TestPriority extends TransactionPriority {
  const _TestPriority() : super(title: "medium", raw: 1);
}

class _Settings extends Fake implements SettingsStore {
  _Settings({Map<String, bool>? states, TransactionPriority? priority = const _TestPriority()})
    : _states = states ?? {},
      _priority = priority;

  final Map<String, bool> _states;
  final TransactionPriority? _priority;

  @override
  TransactionPriority? getPriority(WalletType walletType, {int? chainId}) => _priority;

  @override
  int get customBitcoinFeeRate => 7;

  @override
  ObservableMap<String, bool> get pegarouteProviderStates => ObservableMap.of(_states);

  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;
}

class _FakeBalance extends Balance {
  _FakeBalance(Money available) : super(available, Money.zero(available.currency));
}

class _FakeWalletAddresses extends Fake implements WalletAddresses {
  _FakeWalletAddresses(this._address);

  final String _address;

  @override
  String get addressForExchange => _address;
}

class _FakeWallet extends Fake implements WalletBase {
  _FakeWallet({
    required this.currency,
    required String exchangeAddress,
    required this.balance,
  }) : walletAddresses = _FakeWalletAddresses(exchangeAddress);

  @override
  final CryptoCurrency currency;

  @override
  final ObservableMap<CryptoCurrency, Balance> balance;

  @override
  final WalletAddresses walletAddresses;

  @override
  WalletType get type => WalletType.bitcoin;

  @override
  int? get chainId => null;

  @override
  SyncStatus get syncStatus => const NotConnectedSyncStatus();

  @override
  bool get isHardwareWallet => false;

  @override
  Future<void> updateEstimatedFeesParams(TransactionPriority? priority) async {}
}

class _FakeBtcWallet extends _FakeWallet implements CoinControlWallet {
  _FakeBtcWallet({
    required super.exchangeAddress,
    required List<Unspent> unspents,
    Set<String> frozenIds = const {},
    this.feeSats = 1000,
    this.spendableError,
    this.frozenError,
    this.refreshedUnspents,
    this.refreshError,
    int? balanceSats,
  }) : _unspents = unspents,
       _frozenIds = frozenIds,
       super(
         currency: _btc,
         balance: ObservableMap.of({
           _btc: _FakeBalance(
             Money.fromInt(
               balanceSats ?? unspents.fold<int>(0, (sum, coin) => sum + coin.value),
               _btc,
             ),
           ),
         }),
       );

  List<Unspent> _unspents;
  final Set<String> _frozenIds;
  final int feeSats;
  final Error? spendableError;
  final Error? frozenError;

  /// What the server lists; the wallet may still hold an older list until it refreshes.
  final List<Unspent>? refreshedUnspents;
  final Error? refreshError;
  int refreshCount = 0;

  @override
  List<Unspent> get unspents => _unspents;

  @override
  Future<Set<String>> frozenIds() async {
    if (frozenError != null) {
      throw frozenError!;
    }
    return _frozenIds;
  }

  @override
  Future<List<Unspent>> spendableCoins({
    CoinSelection selection = const AllCoinSelection(),
    UnspentCoinType coinType = UnspentCoinType.any,
  }) async {
    if (spendableError != null) {
      throw spendableError!;
    }
    return _unspents
        .where((coin) => !_frozenIds.contains(coin.id) && selection.allows(coin))
        .toList();
  }

  @override
  Future<Money> estimateSendAllAmount({
    required TransactionPriority priority,
    CoinSelection selection = const AllCoinSelection(),
    UnspentCoinType coinType = UnspentCoinType.any,
    int? customFeeRate,
  }) async {
    final coins = await spendableCoins(selection: selection, coinType: coinType);
    final total = coins.fold<int>(0, (sum, coin) => sum + coin.value);
    final sendable = total > feeSats ? total - feeSats : 0;
    return Money.fromInt(sendable, _btc);
  }

  @override
  Future<void> refreshUnspents() async {
    refreshCount++;
    if (refreshError != null) {
      throw refreshError!;
    }
    _unspents = refreshedUnspents ?? _unspents;
  }

  @override
  Future<void> setFrozen(String coinId, bool frozen) async {}

  @override
  Future<void> refreshBalanceAfterFreeze() async {}

  @override
  Future<int> frozenBalance() async => 0;

  @override
  Uri? coinControlUrl(String txId) => null;

  @override
  bool allowsCoinType(Unspent coin, UnspentCoinType coinType) => true;
}

class _SilentUnspent extends Unspent {
  _SilentUnspent(String address, String hash, int value, int vout)
      : super(address, hash, value, vout, null);

  @override
  bool get isSilentPayment => true;
}

class _FakeAppStore extends Fake implements AppStore {
  _FakeAppStore(
    this.wallet, {
    Map<String, bool>? providerStates,
    TransactionPriority? priority = const _TestPriority(),
  }) : settingsStore = _Settings(states: providerStates, priority: priority);

  @override
  final WalletBase? wallet;

  @override
  final SettingsStore settingsStore;
}

Unspent _coin(String address, String hash, int value, {int confirmations = 1}) =>
    Unspent(address, hash, value, 0, null)..confirmations = confirmations;

PegarouteExchangeProvider _provider(
  MockProxyWrapper mock, {
  AppStore? appStore,
  Set<String>? routeProviders,
  ExchangeProviderDescription description = ExchangeProviderDescription.pegaroute,
}) => PegarouteExchangeProvider(
  description: description,
  routeProviders:
      routeProviders ??
      (description == ExchangeProviderDescription.pegarouteCex
          ? PegarouteExchangeProvider.cexRouteProviders
          : {"squid", "instaswap"}),
  settingsStore: appStore?.settingsStore,
  appStore: appStore,
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

FloatingRateRequest _floating({
  String amount = "0.001",
  bool isExternalSend = false,
  String? refundAddress,
}) => FloatingRateRequest(
  depositAmount: Money.parse(amount, _btc),
  payoutCurrency: _eth,
  isExternalSend: isExternalSend,
  refundAddress: refundAddress,
);

TradeRequest _trade({String refundAddress = "", String amount = "0.001"}) => TradeRequest(
  refundAddress: refundAddress,
  payoutAddress: "0x1111111111111111111111111111111111111111",
  depositAmount: Money.parse(amount, _btc),
  payoutAmount: Money.parse("20", _eth),
  isFixedRate: false,
);

String _quote({
  required String provider,
  required String quoteId,
  String inputAmount = "0.001",
  String expectedOutput = "20",
  List<Map<String, dynamic>> warnings = const [],
}) => jsonEncode({
  "quoteId": quoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": warnings.isEmpty
      ? [
          {
            "provider": provider,
            "providerType": "api-provider",
            "expectedOutput": expectedOutput,
            "estimatedTimeSeconds": 120,
            "inputAmount": inputAmount,
            "minAmount": "0.0001",
            "memo": null,
            "inboundAddress": pegarouteDepositAddress,
          },
        ]
      : [],
  "warnings": warnings,
});

Map<String, dynamic> _warning(
  String provider,
  String code, {
  String? minAmount,
  String? maxAmount,
  String token = "BTC",
}) => {
  "provider": provider,
  "code": code,
  "message": "provider message",
  "userMessage": "provider user message",
  "retryable": false,
  "retryAfterSeconds": null,
  "details": {
    "minAmount": ?minAmount,
    "maxAmount": ?maxAmount,
    "token": token,
  },
};

String _swap({String provider = "squid", String inputAmount = "0.001", String expectedOutput = "20"}) {
  final baseUnits = Money.parse(inputAmount, _btc).toStringWithPrecision(useBaseUnit: true);
  return jsonEncode({
    "transactionId": pegarouteSwapId,
    "status": "pending",
    "providerType": "api-provider",
    "route": {"provider": provider, "expectedOutput": expectedOutput, "estimatedTimeSeconds": 120},
    "execution": {
      "family": "utxo",
      "mode": "payment-with-memo",
      "to": pegarouteDepositAddress,
      "amount": {"display": inputAmount, "baseUnits": baseUnits},
      "memo": null,
      "gasRate": null,
    },
    "provider": {"name": provider, "referenceId": null, "details": null},
  });
}

Set<String> _queryProviders(MockRequest request) =>
    (request.query["providers"] ?? "").split(",").where((p) => p.isNotEmpty).toSet();

void main() {
  test("fresh unused address with funds on older one uses funded sender for Squid quote and swap", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          final providers = _queryProviders(request);
          if (providers.length == 1 && providers.single == "squid") {
            return MockResponse(
              _quote(provider: "squid", quoteId: "quote-squid", expectedOutput: "20"),
            );
          }
          if (providers.contains("instaswap")) {
            return MockResponse(
              _quote(provider: "instaswap", quoteId: "quote-insta", expectedOutput: "15"),
            );
          }
          return MockResponse(
            jsonEncode({
              "quoteId": "quote-all",
              "expiresAt": "2030-01-01T00:00:00.000Z",
              "routes": [
                {
                  "provider": "squid",
                  "providerType": "api-provider",
                  "expectedOutput": "20",
                  "estimatedTimeSeconds": 120,
                  "inputAmount": "0.001",
                  "minAmount": "0.0001",
                  "memo": null,
                  "inboundAddress": pegarouteDepositAddress,
                },
                {
                  "provider": "instaswap",
                  "providerType": "api-provider",
                  "expectedOutput": "15",
                  "estimatedTimeSeconds": 120,
                  "inputAmount": "0.001",
                  "minAmount": "0.0001",
                  "memo": null,
                  "inboundAddress": pegarouteDepositAddress,
                },
              ],
              "warnings": [],
            }),
          );
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(_swap());
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-coin", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating());
    await provider.createTrade(request: _trade(refundAddress: _fresh));

    final quotes = mock.requestsTo("/quote");
    final squidQuotes = quotes.where((q) => _queryProviders(q).contains("squid")).toList();
    expect(squidQuotes, hasLength(1));
    expect(squidQuotes.single.query["senderAddress"], _older);
    expect(squidQuotes.single.query.containsKey("refundAddress"), isFalse);
    final swap = jsonDecode(mock.requestsTo("/swap").single.body!) as Map<String, dynamic>;
    expect(swap["quoteId"], "quote-squid");
    expect(swap["senderAddress"], _older);
    expect(swap.containsKey("refundAddress"), isFalse);
  });

  test("no address alone covers the amount leaves Squid out and quotes other providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(provider: "instaswap", quoteId: "quote-insta"));
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [
        _coin(_older, "older-1", 60000),
        _coin(_other, "other-1", 60000),
      ],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating());

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"instaswap"});
    expect(quote.query["senderAddress"], _fresh);
    expect(quote.query.containsKey("refundAddress"), isFalse);
  });

  test("Squid only candidate with no address enough sends no request and explains why", () async {
    final mock = PegarouteMockProxyWrapper();
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [
        _coin(_older, "older-1", 60000),
        _coin(_other, "other-1", 60000),
      ],
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await expectLater(
      provider.fetchRate(_floating()),
      throwsA(predicate((e) => e.toString().contains("Squid needs one Bitcoin address"))),
    );
    expect(mock.requestsTo("/quote"), isEmpty);
  });

  test("amount that fits without network fee does not qualify", () async {
    final mock = PegarouteMockProxyWrapper();
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 100000)],
      feeSats: 1000,
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await expectLater(
      provider.fetchRate(_floating(amount: "0.001")),
      throwsA(predicate((e) => e.toString().contains("Squid needs one Bitcoin address"))),
    );
    expect(mock.requestsTo("/quote"), isEmpty);
  });

  test("skips frozen, silent payment and unsupported address types", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "squid", quoteId: "quote-squid"))
          : null,
    );
    final frozenCoin = _coin(_older, "frozen-1", 50000);
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [
        _coin(_older, "older-spendable", 500000),
        frozenCoin,
        _SilentUnspent(_p2tr, "silent-1", 500000, 0)..confirmations = 1,
        _coin(_p2wsh, "p2wsh-1", 500000),
        _coin(_p2pkh, "p2pkh-1", 500000),
        _coin(_other, "other-1", 200000),
      ],
      frozenIds: {frozenCoin.id},
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await provider.fetchRate(_floating());

    final quote = mock.requestsTo("/quote").single;
    expect(quote.query["senderAddress"], _other);
    expect(quote.query.containsKey("refundAddress"), isFalse);
  });

  test("P2TR funded address is accepted", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "squid", quoteId: "quote-squid"))
          : null,
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_p2tr, "p2tr-1", 300000)],
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await provider.fetchRate(_floating());

    expect(mock.requestsTo("/quote").single.query["senderAddress"], _p2tr);
  });

  test("confirmed coins are preferred over a larger unconfirmed address", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "squid", quoteId: "quote-squid"))
          : null,
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [
        _coin(_older, "unconfirmed", 500000, confirmations: 0),
        _coin(_other, "confirmed", 200000),
      ],
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await provider.fetchRate(_floating());

    expect(mock.requestsTo("/quote").single.query["senderAddress"], _other);
  });

  test("largest sendable address wins and coin order does not change the pick", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "squid", quoteId: "quote-squid"))
          : null,
    );
    final a = _coin(_older, "older-1", 300000);
    final b = _coin(_other, "other-1", 200000);
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [a, b],
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await provider.fetchRate(_floating());
    expect(mock.requestsTo("/quote").single.query["senderAddress"], _older);

    final reverseMock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "squid", quoteId: "quote-squid"))
          : null,
    );
    final reverseWallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [b, a],
    );
    final reverseProvider = _provider(
      reverseMock,
      appStore: _FakeAppStore(reverseWallet),
      routeProviders: {"squid"},
    );

    await reverseProvider.fetchRate(_floating());
    expect(reverseMock.requestsTo("/quote").single.query["senderAddress"], _older);
  });

  test("equal funded and current addresses send one quote request", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "squid", quoteId: "quote-squid"))
          : null,
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _older,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating());

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"instaswap", "squid"});
    expect(quote.query["senderAddress"], _older);
    expect(quote.query.containsKey("refundAddress"), isFalse);
  });

  test("explicit custom refund keeps one request with current sender and that refund", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(provider: "instaswap", quoteId: "quote-insta"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(_swap(provider: "instaswap"));
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.createTrade(request: _trade(refundAddress: _customRefund));

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"instaswap", "squid"});
    expect(quote.query["senderAddress"], _fresh);
    expect(quote.query["refundAddress"], _customRefund);
    final swap = jsonDecode(mock.requestsTo("/swap").single.body!) as Map<String, dynamic>;
    expect(swap["senderAddress"], _fresh);
    expect(swap["refundAddress"], _customRefund);
  });

  test("other provider wins with its own quote id and current sender", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          final providers = _queryProviders(request);
          if (providers.length == 1 && providers.single == "squid") {
            return MockResponse(
              _quote(provider: "squid", quoteId: "quote-squid", expectedOutput: "18"),
            );
          }
          if (providers.length == 1 && providers.single == "instaswap") {
            return MockResponse(
              _quote(provider: "instaswap", quoteId: "quote-insta", expectedOutput: "20"),
            );
          }
          return MockResponse(_quote(provider: "instaswap", quoteId: "quote-all", expectedOutput: "20"));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(_swap(provider: "instaswap", expectedOutput: "20"));
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating());
    await provider.createTrade(request: _trade(refundAddress: _fresh));

    final quotes = mock.requestsTo("/quote");
    final squidQuote = quotes.firstWhere((q) => _queryProviders(q).single == "squid");
    expect(squidQuote.query["senderAddress"], _older);
    expect(squidQuote.query.containsKey("refundAddress"), isFalse);
    final instaQuote = quotes.firstWhere((q) => _queryProviders(q).single == "instaswap");
    expect(instaQuote.query["senderAddress"], _fresh);
    expect(instaQuote.query.containsKey("refundAddress"), isFalse);
    final swap = jsonDecode(mock.requestsTo("/swap").single.body!) as Map<String, dynamic>;
    expect(swap["quoteId"], "quote-insta");
    expect(swap["senderAddress"], _fresh);
    expect(swap.containsKey("refundAddress"), isFalse);
  });

  test("one failing branch still uses the other branch route", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          final providers = _queryProviders(request);
          if (providers.length == 1 && providers.single == "squid") {
            return MockResponse(
              pegarouteError("PROVIDER_UNAVAILABLE", userMessage: "Squid down"),
              statusCode: 503,
            );
          }
          return MockResponse(_quote(provider: "instaswap", quoteId: "quote-insta"));
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    final rate = await provider.fetchRate(_floating());
    expect(rate.provider, ExchangeProviderDescription.pegaroute);
    expect(mock.requestsTo("/quote"), hasLength(2));
  });

  test("429 on one branch still sets the provider cooldown", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          final providers = _queryProviders(request);
          if (providers.length == 1 && providers.single == "squid") {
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
          return MockResponse(_quote(provider: "instaswap", quoteId: "quote-insta"));
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));
    final request = _floating();

    await provider.fetchRate(request);
    expect(mock.requestsTo("/quote"), hasLength(2));
    await expectLater(
      provider.fetchRate(request),
      throwsA(predicate((e) => e.toString().contains("rate limited"))),
    );
    expect(mock.requestsTo("/quote"), hasLength(2));
  });

  test("retry after PROVIDER_CHANGED uses the new selection sender", () async {
    var round = 0;
    var swapCalls = 0;
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          final providers = _queryProviders(request);
          if (round == 0) {
            if (providers.length == 1 && providers.single == "squid") {
              return MockResponse(
                _quote(provider: "squid", quoteId: "squid-1", expectedOutput: "20"),
              );
            }
            return MockResponse(
              _quote(provider: "instaswap", quoteId: "insta-1", expectedOutput: "15"),
            );
          }
          if (providers.length == 1 && providers.single == "squid") {
            return MockResponse(
              _quote(provider: "squid", quoteId: "squid-2", expectedOutput: "20"),
            );
          }
          return MockResponse(
            _quote(provider: "instaswap", quoteId: "insta-2", expectedOutput: "30"),
          );
        }
        if (request.method == "POST" && request.path == "/swap") {
          swapCalls++;
          if (swapCalls == 1) {
            round = 1;
            return MockResponse(
              pegarouteError("PROVIDER_CHANGED", userMessage: "retry me"),
              statusCode: 409,
            );
          }
          return MockResponse(_swap(provider: "instaswap", expectedOutput: "30"));
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating());
    await provider.createTrade(request: _trade(refundAddress: _fresh));

    final swaps = mock.requestsTo("/swap");
    expect(swaps, hasLength(2));
    final firstBody = jsonDecode(swaps[0].body!) as Map<String, dynamic>;
    expect(firstBody["quoteId"], "squid-1");
    expect(firstBody["senderAddress"], _older);
    final secondBody = jsonDecode(swaps[1].body!) as Map<String, dynamic>;
    expect(secondBody["quoteId"], "insta-2");
    expect(secondBody["senderAddress"], _fresh);
    final quotes = mock.requestsTo("/quote");
    expect(quotes, hasLength(4));
    expect(quotes.last.query["amount"], "0.001");
    expect(quotes.last.query["senderAddress"], _fresh);
  });

  test("limit re-quote recomputes the funded sender for the new amount", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          final providers = _queryProviders(request);
          if (request.query["amount"] == "0.001") {
            return MockResponse(
              _quote(
                provider: providers.contains("squid") ? "squid" : "instaswap",
                quoteId: "no-route-1",
                warnings: [
                  _warning(
                    providers.contains("squid") ? "squid" : "instaswap",
                    "AMOUNT_TOO_LOW",
                    minAmount: "0.003",
                  ),
                ],
              ),
            );
          }
          if (providers.length == 1 && providers.single == "squid") {
            return MockResponse(
              _quote(
                provider: "squid",
                quoteId: "squid-2",
                inputAmount: "0.003",
                expectedOutput: "30",
              ),
            );
          }
          return MockResponse(
            _quote(
              provider: "instaswap",
              quoteId: "insta-2",
              inputAmount: "0.003",
              expectedOutput: "20",
            ),
          );
        }
        return null;
      },
    );
    final confirmedCoin = _coin(_older, "confirmed", 200000);
    final unconfirmedCoin = _coin(_other, "unconfirmed", 500000, confirmations: 0);
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [confirmedCoin, unconfirmedCoin],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating(amount: "0.001"));

    final quotes = mock.requestsTo("/quote");
    expect(quotes, hasLength(4));
    expect(quotes.first.query["amount"], "0.001");
    expect(quotes.first.query["senderAddress"], _older);
    final requoteSquid = quotes.lastWhere((q) => _queryProviders(q).single == "squid");
    expect(requoteSquid.query["amount"], "0.003");
    expect(requoteSquid.query["senderAddress"], _other);
    expect(requoteSquid.query.containsKey("refundAddress"), isFalse);
  });

  test("fetchLimits leaves requests unchanged", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "instaswap", quoteId: "quote-all"))
          : null,
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchLimits(from: _btc, to: _eth, isFixedRateMode: false);

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"instaswap", "squid"});
    expect(quote.query.containsKey("senderAddress"), isFalse);
    expect(quote.query.containsKey("refundAddress"), isFalse);
  });

  test("external sends keep one DEPOSIT request", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "instaswap", quoteId: "quote-all"))
          : null,
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating(isExternalSend: true, refundAddress: _customRefund));

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"instaswap", "squid"});
    expect(quote.query["fundingType"], "DEPOSIT");
    expect(quote.query["refundAddress"], _customRefund);
    expect(quote.query.containsKey("senderAddress"), isFalse);
  });

  test("non-BTC sources keep one request with the current sender", () async {
    for (final currency in [
      CryptoCurrency.ltc,
      CryptoCurrency.doge,
      CryptoCurrency.eth,
      CryptoCurrency.sol,
    ]) {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(_quote(provider: "instaswap", quoteId: "quote-all"))
            : null,
      );
      final exchangeAddress = currency == CryptoCurrency.eth
          ? "0x1111111111111111111111111111111111111111"
          : currency == CryptoCurrency.sol
          ? "1nc1nerator11111111111111111111111111111111"
          : currency == CryptoCurrency.ltc
          ? "ltc1qzwdt09dgr5nle2fkv7h5s6axgjqpdyp5g5tumz"
          : "D596YFweJQuHY1BbjazZYmAbt8jJPbKehC";
      final wallet = _FakeWallet(
        currency: currency,
        exchangeAddress: exchangeAddress,
        balance: ObservableMap.of({
          currency: _FakeBalance(Money.parse("1", currency)),
        }),
      );
      final provider = _provider(mock, appStore: _FakeAppStore(wallet));

      await provider.fetchRate(
        FloatingRateRequest(
          depositAmount: Money.parse("0.001", currency),
          payoutCurrency: currency == CryptoCurrency.eth ? CryptoCurrency.btc : _eth,
        ),
      );

      final quote = mock.requestsTo("/quote").single;
      expect(quote.query["senderAddress"], exchangeAddress);
      expect(quote.query.containsKey("refundAddress"), isFalse);
    }
  });

  test("fixed rate keeps one request", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(
            jsonEncode({
              "quoteId": "quote-fixed",
              "expiresAt": "2030-01-01T00:00:00.000Z",
              "routes": [
                {
                  "provider": "swapspace",
                  "providerType": "api-provider",
                  "expectedOutput": "20",
                  "estimatedTimeSeconds": 120,
                  "inputAmount": "0.5",
                  "minAmount": "0.0001",
                  "memo": null,
                  "inboundAddress": pegarouteDepositAddress,
                },
              ],
              "warnings": [],
            }),
          );
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"swapspace"},
    );

    await provider.fetchRate(
      FixedRateRequest(
        depositCurrency: _btc,
        payoutAmount: Money.parse("20", _eth),
      ),
    );

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"swapspace"});
    expect(quote.query["senderAddress"], _fresh);
    expect(quote.query["swapDirection"], "EXACT_OUTPUT");
  });
  test("spendableCoins failure leaves Squid out and quotes other providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "instaswap", quoteId: "quote-insta"))
          : null,
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
      spendableError: StateError("spendable failed"),
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating());

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"instaswap"});
    expect(quote.query["senderAddress"], _fresh);
    expect(quote.query.containsKey("refundAddress"), isFalse);
  });

  test("spendableCoins failure with Squid only sends no request and explains why", () async {
    final mock = PegarouteMockProxyWrapper();
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
      spendableError: StateError("spendable failed"),
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await expectLater(
      provider.fetchRate(_floating()),
      throwsA(predicate((e) => e.toString().contains("Squid needs one Bitcoin address"))),
    );
    expect(mock.requestsTo("/quote"), isEmpty);
  });

  test("frozenIds failure leaves Squid out and quotes other providers", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) => request.path == "/quote"
          ? MockResponse(_quote(provider: "instaswap", quoteId: "quote-insta"))
          : null,
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
      frozenError: StateError("frozen failed"),
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await provider.fetchRate(_floating());

    final quote = mock.requestsTo("/quote").single;
    expect(_queryProviders(quote), {"instaswap"});
    expect(quote.query["senderAddress"], _fresh);
    expect(quote.query.containsKey("refundAddress"), isFalse);
  });

  test("frozenIds failure with Squid only sends no request and explains why", () async {
    final mock = PegarouteMockProxyWrapper();
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
      frozenError: StateError("frozen failed"),
    );
    final provider = _provider(
      mock,
      appStore: _FakeAppStore(wallet),
      routeProviders: {"squid"},
    );

    await expectLater(
      provider.fetchRate(_floating()),
      throwsA(predicate((e) => e.toString().contains("Squid needs one Bitcoin address"))),
    );
    expect(mock.requestsTo("/quote"), isEmpty);
  });

  test("missing fee priority leaves Squid out and quotes other providers", () async {
    final originalBitcoin = bitcoin;
    bitcoin = null;
    try {
      final mock = PegarouteMockProxyWrapper(
        onRoute: (request) => request.path == "/quote"
            ? MockResponse(_quote(provider: "instaswap", quoteId: "quote-insta"))
            : null,
      );
      final wallet = _FakeBtcWallet(
        exchangeAddress: _fresh,
        unspents: [_coin(_older, "older-1", 300000)],
      );
      final provider = _provider(
        mock,
        appStore: _FakeAppStore(wallet, priority: null),
      );

      await provider.fetchRate(_floating());

      final quote = mock.requestsTo("/quote").single;
      expect(_queryProviders(quote), {"instaswap"});
      expect(quote.query["senderAddress"], _fresh);
      expect(quote.query.containsKey("refundAddress"), isFalse);
    } finally {
      bitcoin = originalBitcoin;
    }
  });

  test("missing fee priority with Squid only sends no request and explains why", () async {
    final originalBitcoin = bitcoin;
    bitcoin = null;
    try {
      final mock = PegarouteMockProxyWrapper();
      final wallet = _FakeBtcWallet(
        exchangeAddress: _fresh,
        unspents: [_coin(_older, "older-1", 300000)],
      );
      final provider = _provider(
        mock,
        appStore: _FakeAppStore(wallet, priority: null),
        routeProviders: {"squid"},
      );

      await expectLater(
        provider.fetchRate(_floating()),
        throwsA(predicate((e) => e.toString().contains("Squid needs one Bitcoin address"))),
      );
      expect(mock.requestsTo("/quote"), isEmpty);
    } finally {
      bitcoin = originalBitcoin;
    }
  });

  test("both split requests failing rethrows the first error", () async {
    final mock = PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          final providers = _queryProviders(request);
          if (providers.length == 1 && providers.single == "squid") {
            return MockResponse(
              pegarouteError("PROVIDER_UNAVAILABLE", userMessage: "squid failed"),
              statusCode: 503,
            );
          }
          return MockResponse(
            pegarouteError("PROVIDER_UNAVAILABLE", userMessage: "others failed"),
            statusCode: 503,
          );
        }
        return null;
      },
    );
    final wallet = _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "older-1", 300000)],
    );
    final provider = _provider(mock, appStore: _FakeAppStore(wallet));

    await expectLater(
      provider.fetchRate(_floating()),
      throwsA(
        isA<ProviderHttpException>().having(
          (e) => e.message,
          "message",
          contains("squid failed"),
        ),
      ),
    );
    expect(mock.requestsTo("/quote"), hasLength(2));
  });

  group("coin list that still has a spent coin", () {
    PegarouteMockProxyWrapper mockFor(String provider) => PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(
            _quote(provider: provider, quoteId: "quote-1", inputAmount: "0.00135758"),
          );
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(_swap(provider: provider, inputAmount: "0.00135758"));
        }
        return null;
      },
    );

    // values of the real case: the spent coin plus the change exceed the balance
    _FakeBtcWallet staleWallet({Error? refreshError}) => _FakeBtcWallet(
      exchangeAddress: _fresh,
      unspents: [_coin(_older, "spent", 171460), _coin(_other, "change", 136862)],
      refreshedUnspents: [_coin(_other, "change", 136862)],
      refreshError: refreshError,
      balanceSats: 136862,
      feeSats: 300,
    );

    test("does not block a swap the wallet can fund", () async {
      final mock = mockFor("instaswap");
      final wallet = staleWallet();
      final provider = _provider(
        mock,
        appStore: _FakeAppStore(wallet),
        routeProviders: {"instaswap"},
      );

      await provider.createTrade(request: _trade(refundAddress: _fresh, amount: "0.00135758"));

      expect(mock.requestsTo("/swap"), hasLength(1));
      expect(wallet.refreshCount, 1);
    });

    test("does not reuse a Squid quote for the address of the spent coin", () async {
      final mock = mockFor("squid");
      final wallet = staleWallet();
      final provider = _provider(
        mock,
        appStore: _FakeAppStore(wallet),
        routeProviders: {"squid"},
      );

      await provider.fetchRate(_floating(amount: "0.00135758"));
      expect(wallet.refreshCount, 0);
      expect(mock.requestsTo("/quote").single.query["senderAddress"], _older);
      await provider.createTrade(request: _trade(refundAddress: _fresh, amount: "0.00135758"));

      expect(mock.requestsTo("/quote").last.query["senderAddress"], _other);
      final swap = jsonDecode(mock.requestsTo("/swap").single.body!) as Map<String, dynamic>;
      expect(swap["senderAddress"], _other);
    });

    test("still refuses an amount above the real balance", () async {
      final mock = mockFor("instaswap");
      final provider = _provider(
        mock,
        appStore: _FakeAppStore(staleWallet()),
        routeProviders: {"instaswap"},
      );

      await expectLater(
        provider.createTrade(request: _trade(refundAddress: _fresh, amount: "0.002")),
        throwsA(anything),
      );
      expect(mock.requestsTo("/swap"), isEmpty);
    });

    test("creates no swap when the refresh fails", () async {
      final mock = mockFor("instaswap");
      final provider = _provider(
        mock,
        appStore: _FakeAppStore(staleWallet(refreshError: StateError("offline"))),
        routeProviders: {"instaswap"},
      );

      await expectLater(
        provider.createTrade(request: _trade(refundAddress: _fresh, amount: "0.00135758")),
        throwsStateError,
      );
      expect(mock.requestsTo("/swap"), isEmpty);
    });
  });
}
