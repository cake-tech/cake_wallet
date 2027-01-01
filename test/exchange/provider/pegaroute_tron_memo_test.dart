import "dart:convert";

import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_api_schema.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/new-ui/services/transaction_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/sync_status.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/tron_token.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _memo = "=:ETH.ETH:0x1111111111111111111111111111111111111111:0/1/0";
const _tronVault = "T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb";

final _usdtTron = TronToken(
  name: "Tether USD",
  symbol: "USDT",
  contractAddress: "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t",
  decimal: 6,
);

class _Settings extends Fake implements SettingsStore {
  @override
  TransactionPriority? getPriority(WalletType walletType, {int? chainId}) => null;
}

class _FakeAppStore extends Fake implements AppStore {
  _FakeAppStore({required this.wallet, required this.settingsStore});

  @override
  final WalletBase? wallet;

  @override
  final SettingsStore settingsStore;
}

class _FakeFiatConversionStore extends Fake implements FiatConversionStore {}

class _FakePendingTransaction extends Fake implements PendingTransaction {}

class _FakeWallet extends Fake implements WalletBase {
  _FakeWallet({required this.type, required this.currency, this.isHardwareWallet = false});

  @override
  final WalletType type;

  @override
  final CryptoCurrency currency;

  @override
  final bool isHardwareWallet;

  @override
  int? get chainId => null;

  @override
  SyncStatus get syncStatus => const NotConnectedSyncStatus();

  Object? credentials;

  @override
  Future<PendingTransaction> createTransaction(Object credentials) async {
    this.credentials = credentials;
    return _FakePendingTransaction();
  }
}

PegarouteExchangeProvider _provider({
  required MockProxyWrapper mock,
  TransactionService? transactionService,
  AppStore? appStore,
  FiatConversionStore? fiatConversionStore,
  bool hardwareWallet = false,
}) => PegarouteExchangeProvider(
  description: ExchangeProviderDescription.pegaroute,
  routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
  isHardwareWallet: () => hardwareWallet,
  transactionService: transactionService,
  appStore: appStore,
  fiatConversionStore: fiatConversionStore,
  proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
);

TradeRequest _request({
  required CryptoCurrency from,
  CryptoCurrency to = CryptoCurrency.eth,
  String deposit = "2",
  String payout = "500",
}) => TradeRequest(
  refundAddress: "refund-address",
  payoutAddress: "payout-address",
  depositAmount: Money.parse(deposit, from),
  payoutAmount: Money.parse(payout, to),
  isFixedRate: false,
);

String _quote({String inputAmount = "2"}) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [
    {
      "provider": "thorchain",
      "providerType": "api-provider",
      "expectedOutput": "500",
      "estimatedTimeSeconds": 120,
      "inputAmount": inputAmount,
      "minAmount": "0.001",
      "memo": null,
      "inboundAddress": pegarouteDepositAddress,
    },
  ],
  "warnings": [],
});

Map<String, dynamic> _execution({
  String? memo,
  String to = _tronVault,
  String amount = "2000000",
}) => {
  "family": "tron",
  "mode": "deposit-transfer",
  "to": to,
  "amount": {"display": "2", "baseUnits": amount},
  "memo": memo,
};

String _swap(Map<String, dynamic> execution) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {"provider": "thorchain", "expectedOutput": "500", "estimatedTimeSeconds": 120},
  "execution": execution,
  "provider": {"name": "thorchain", "referenceId": null, "details": null},
});

MockProxyWrapper _mock(Map<String, dynamic> execution) => PegarouteMockProxyWrapper(
  onRoute: (request) {
    if (request.method == "GET" && request.path == "/quote") {
      return MockResponse(_quote());
    }
    if (request.method == "POST" && request.path == "/swap") {
      return MockResponse(_swap(execution));
    }
    return null;
  },
);

PegarouteTrade _manualTrade({
  required CryptoCurrency from,
  required String to,
  required String? memo,
  String amount = "2000000",
}) => PegarouteTrade(
  execution: PegarouteSwapExecution(
    family: "tron",
    mode: "deposit-transfer",
    to: to,
    amount: PegarouteTokenAmount(display: "2", baseUnits: BigInt.parse(amount)),
    memo: memo,
  ),
  state: TradeState.created,
  depositAmount: Money.parse("2", from),
  payoutAmount: Money.parse("500", CryptoCurrency.eth),
  id: pegarouteSwapId,
  provider: ExchangeProviderDescription.pegaroute,
  fundingAddress: to,
  payoutAddress: "payout-address",
  refundAddress: "refund-address",
  routerData: "",
  routerValue: "",
  memo: memo,
);

void main() {
  group("createTrade Tron memo validation", () {
    test("accepts a memo for native TRX", () async {
      final provider = _provider(mock: _mock(_execution(memo: _memo)));

      final trade =
          await provider.createTrade(request: _request(from: CryptoCurrency.trx)) as PegarouteTrade;

      expect(trade.execution.memo, _memo);
      expect(trade.memo, _memo);
      expect(trade.fundingAddress, _tronVault);
    });

    test("accepts a memo for a TRC20 source", () async {
      final provider = _provider(mock: _mock(_execution(memo: _memo)));

      final trade =
          await provider.createTrade(request: _request(from: _usdtTron)) as PegarouteTrade;

      expect(trade.execution.memo, _memo);
      expect(trade.memo, _memo);
      expect(trade.fundingAddress, _tronVault);
      expect(trade.depositAmount, Money.parse("2", _usdtTron));
    });

    test("accepts a memo for Cake's USDTTron currency", () async {
      final provider = _provider(mock: _mock(_execution(memo: _memo)));

      final trade = await provider.createTrade(
        request: _request(from: CryptoCurrency.usdttrc20),
      ) as PegarouteTrade;

      expect(trade.execution.memo, _memo);
      expect(trade.memo, _memo);
      expect(trade.depositAmount, Money.parse("2", CryptoCurrency.usdttrc20));
    });

    test("rejects an empty memo", () async {
      final provider = _provider(mock: _mock(_execution(memo: "")));

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.trx)),
        throwsA(predicate((e) => e.toString().contains("memo is empty"))),
      );
    });

    test("rejects a memo longer than 250 UTF-8 bytes", () async {
      final memo = "é" * 126; // 252 bytes
      expect(utf8.encode(memo), hasLength(252));
      final provider = _provider(mock: _mock(_execution(memo: memo)));

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.trx)),
        throwsA(predicate((e) => e.toString().contains("250 UTF-8 bytes"))),
      );
    });

    test("accepts a memo of exactly 250 UTF-8 bytes", () async {
      final memo = "m" * 250;
      final provider = _provider(mock: _mock(_execution(memo: memo)));

      final trade =
          await provider.createTrade(request: _request(from: CryptoCurrency.trx)) as PegarouteTrade;
      expect(trade.memo, memo);
    });

    test("rejects an invalid Tron recipient", () async {
      final provider = _provider(
        mock: _mock(_execution(memo: _memo, to: pegarouteDepositAddress)),
      );

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.trx)),
        throwsA(predicate((e) => e.toString().contains("not valid for TRON"))),
      );
    });

    test("rejects an execution amount that differs from the route input", () async {
      final provider = _provider(
        mock: _mock(_execution(memo: _memo, amount: "1000000")),
      );

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.trx)),
        throwsA(predicate((e) => e.toString().contains("does not match"))),
      );
    });

    test("rejects a memo on hardware wallets", () async {
      final provider = _provider(mock: _mock(_execution(memo: _memo)), hardwareWallet: true);

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.trx)),
        throwsA(predicate((e) => e.toString().contains("hardware wallets"))),
      );
    });

    test("keeps refusing TRC20 memos that are empty, too long, misdirected, wrong, or on hardware", () async {
      final cases = <({
        Map<String, dynamic> execution,
        String error,
        bool hardware,
      })>[
        (execution: _execution(memo: ""), error: "memo is empty", hardware: false),
        (execution: _execution(memo: "é" * 126), error: "250 UTF-8 bytes", hardware: false),
        (
          execution: _execution(memo: _memo, to: pegarouteDepositAddress),
          error: "not valid for TRON",
          hardware: false,
        ),
        (execution: _execution(memo: _memo, amount: "1000000"), error: "does not match", hardware: false),
        (execution: _execution(memo: _memo), error: "hardware wallets", hardware: true),
      ];

      for (final testCase in cases) {
        final provider = _provider(
          mock: _mock(testCase.execution),
          hardwareWallet: testCase.hardware,
        );
        await expectLater(
          provider.createTrade(request: _request(from: _usdtTron)),
          throwsA(predicate((e) => e.toString().contains(testCase.error))),
        );
      }
    });
  });

  group("createTransaction Tron memo deposits", () {
    Future<(PendingTransaction?, _FakeWallet)> build(
      String memo, {
      bool hardwareWallet = false,
    }) async {
      final wallet = _FakeWallet(
        type: WalletType.tron,
        currency: CryptoCurrency.trx,
        isHardwareWallet: hardwareWallet,
      );
      final appStore = _FakeAppStore(wallet: wallet, settingsStore: _Settings());
      final service = TransactionService(appStore: appStore);
      final provider = _provider(
        mock: _mock(_execution(memo: memo)),
        transactionService: service,
        appStore: appStore,
        fiatConversionStore: _FakeFiatConversionStore(),
      );

      final trade =
          await provider.createTrade(request: _request(from: CryptoCurrency.trx)) as PegarouteTrade;
      final tx = await provider.createTransaction(
        wallet,
        trade,
        coinSelection: SpecificCoinSelection(["tron-utxo"]),
      );
      return (tx, wallet);
    }

    test("passes a memo through unchanged with the exact amount", () async {
      for (final memo in [_memo, "1234"]) {
        final (tx, wallet) = await build(memo);

        expect(tx, isA<PendingTransaction>());
        final credentials = wallet.credentials!;
        final outputs = (credentials as dynamic).outputs as List<dynamic>;
        final output = outputs.single as dynamic;
        expect(output.address, _tronVault);
        expect(output.memo, memo);
        expect(output.cryptoAmount, Money.parse("2", CryptoCurrency.trx));
        expect(output.sendAll, isFalse);
        expect((credentials as dynamic).currency, CryptoCurrency.trx);
      }
    });

    test("plain Tron deposits build an exact non-send-all output", () async {
      final wallet = _FakeWallet(type: WalletType.tron, currency: CryptoCurrency.trx);
      final appStore = _FakeAppStore(wallet: wallet, settingsStore: _Settings());
      final service = TransactionService(appStore: appStore);
      final provider = _provider(
        mock: _mock(_execution(memo: null)),
        transactionService: service,
        appStore: appStore,
        fiatConversionStore: _FakeFiatConversionStore(),
      );

      final trade =
          await provider.createTrade(request: _request(from: CryptoCurrency.trx)) as PegarouteTrade;
      final tx = await provider.createTransaction(wallet, trade);

      expect(tx, isA<PendingTransaction>());
      final credentials = wallet.credentials!;
      final outputs = (credentials as dynamic).outputs as List<dynamic>;
      final output = outputs.single as dynamic;
      expect(output.address, _tronVault);
      expect(output.memo, isNull);
      expect(output.cryptoAmount, Money.parse("2", CryptoCurrency.trx));
      expect(output.sendAll, isFalse);
      expect((credentials as dynamic).currency, CryptoCurrency.trx);
    });

    test("rejects hardware wallets in createTransaction", () async {
      final wallet = _FakeWallet(
        type: WalletType.tron,
        currency: CryptoCurrency.trx,
        isHardwareWallet: true,
      );
      final provider = _provider(mock: PegarouteMockProxyWrapper());

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(from: CryptoCurrency.trx, to: _tronVault, memo: _memo),
        ),
        throwsA(predicate((e) => e.toString().contains("hardware wallets"))),
      );
      expect(wallet.credentials, isNull);
    });

    test("accepts a TRC20 source with a memo in createTransaction", () async {
      final wallet = _FakeWallet(type: WalletType.tron, currency: _usdtTron);
      final appStore = _FakeAppStore(wallet: wallet, settingsStore: _Settings());
      final service = TransactionService(appStore: appStore);
      final provider = _provider(
        mock: PegarouteMockProxyWrapper(),
        transactionService: service,
        appStore: appStore,
        fiatConversionStore: _FakeFiatConversionStore(),
      );

      final tx = await provider.createTransaction(
        wallet,
        _manualTrade(from: _usdtTron, to: _tronVault, memo: _memo, amount: "2000000"),
        coinSelection: SpecificCoinSelection(["tron-utxo"]),
      );

      expect(tx, isA<PendingTransaction>());
      final credentials = wallet.credentials!;
      final outputs = (credentials as dynamic).outputs as List<dynamic>;
      final output = outputs.single as dynamic;
      expect(output.address, _tronVault);
      expect(output.memo, _memo);
      expect(output.cryptoAmount, Money.parse("2", _usdtTron));
      expect(output.sendAll, isFalse);
      expect((credentials as dynamic).currency, _usdtTron);
    });

    test("creates and sends a USDT memo deposit with the exact memo and amount", () async {
      final wallet = _FakeWallet(type: WalletType.tron, currency: _usdtTron);
      final appStore = _FakeAppStore(wallet: wallet, settingsStore: _Settings());
      final service = TransactionService(appStore: appStore);
      final provider = _provider(
        mock: _mock(_execution(memo: _memo)),
        transactionService: service,
        appStore: appStore,
        fiatConversionStore: _FakeFiatConversionStore(),
      );

      final trade =
          await provider.createTrade(request: _request(from: _usdtTron)) as PegarouteTrade;
      final tx = await provider.createTransaction(
        wallet,
        trade,
        coinSelection: SpecificCoinSelection(["tron-utxo"]),
      );

      expect(tx, isA<PendingTransaction>());
      final credentials = wallet.credentials!;
      final outputs = (credentials as dynamic).outputs as List<dynamic>;
      final output = outputs.single as dynamic;
      expect(output.address, _tronVault);
      expect(output.memo, _memo);
      expect(output.cryptoAmount, Money.parse("2", _usdtTron));
      expect(output.sendAll, isFalse);
      expect((credentials as dynamic).currency, _usdtTron);
    });

    test("rejects a TRC20 memo on hardware wallets in createTransaction", () async {
      final wallet = _FakeWallet(
        type: WalletType.tron,
        currency: _usdtTron,
        isHardwareWallet: true,
      );
      final provider = _provider(mock: PegarouteMockProxyWrapper());

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(from: _usdtTron, to: _tronVault, memo: _memo, amount: "2000000"),
        ),
        throwsA(predicate((e) => e.toString().contains("hardware wallets"))),
      );
      expect(wallet.credentials, isNull);
    });

    test("rejects an invalid TRC20 recipient in createTransaction", () async {
      final wallet = _FakeWallet(type: WalletType.tron, currency: _usdtTron);
      final appStore = _FakeAppStore(wallet: wallet, settingsStore: _Settings());
      final service = TransactionService(appStore: appStore);
      final provider = _provider(
        mock: PegarouteMockProxyWrapper(),
        transactionService: service,
        appStore: appStore,
        fiatConversionStore: _FakeFiatConversionStore(),
      );

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(from: _usdtTron, to: pegarouteDepositAddress, memo: _memo, amount: "2000000"),
        ),
        throwsA(predicate((e) => e.toString().contains("not valid for TRON"))),
      );
      expect(wallet.credentials, isNull);
    });

    test("keeps refusing empty, too long, and wrong-amount TRC20 memos in createTransaction", () async {
      final cases = <({String memo, String amount, String error})>[
        (memo: "", amount: "2000000", error: "memo is empty"),
        (memo: "é" * 126, amount: "2000000", error: "250 UTF-8 bytes"),
        (memo: _memo, amount: "1000000", error: "does not match"),
      ];
      for (final testCase in cases) {
        final wallet = _FakeWallet(type: WalletType.tron, currency: _usdtTron);
        final appStore = _FakeAppStore(wallet: wallet, settingsStore: _Settings());
        final service = TransactionService(appStore: appStore);
        final provider = _provider(
          mock: PegarouteMockProxyWrapper(),
          transactionService: service,
          appStore: appStore,
          fiatConversionStore: _FakeFiatConversionStore(),
        );
        await expectLater(
          provider.createTransaction(
            wallet,
            _manualTrade(
              from: _usdtTron,
              to: _tronVault,
              memo: testCase.memo,
              amount: testCase.amount,
            ),
          ),
          throwsA(predicate((e) => e.toString().contains(testCase.error))),
        );
        expect(wallet.credentials, isNull);
      }
    });

    test("rejects a memo over the limit in createTransaction", () async {
      final wallet = _FakeWallet(type: WalletType.tron, currency: CryptoCurrency.trx);
      final provider = _provider(mock: PegarouteMockProxyWrapper());

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(from: CryptoCurrency.trx, to: _tronVault, memo: "m" * 251),
        ),
        throwsA(predicate((e) => e.toString().contains("250 UTF-8 bytes"))),
      );
      expect(wallet.credentials, isNull);
    });

    test("rejects an execution amount that differs from the deposit amount", () async {
      final wallet = _FakeWallet(type: WalletType.tron, currency: CryptoCurrency.trx);
      final provider = _provider(mock: PegarouteMockProxyWrapper());

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(from: CryptoCurrency.trx, to: _tronVault, memo: _memo, amount: "1000000"),
        ),
        throwsA(predicate((e) => e.toString().contains("does not match"))),
      );
      expect(wallet.credentials, isNull);
    });
  });
}
