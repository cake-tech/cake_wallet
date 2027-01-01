import "dart:convert";

import "package:cake_wallet/bitcoin/bitcoin.dart";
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
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _memo = "=:ETH.ETH:0x1111111111111111111111111111111111111111:0/1/0";

const _utxos = <CryptoCurrency, ({WalletType type, String address})>{
  CryptoCurrency.btc: (type: WalletType.bitcoin, address: pegarouteDepositAddress),
  CryptoCurrency.ltc: (
    type: WalletType.litecoin,
    address: "ltc1qzwdt09dgr5nle2fkv7h5s6axgjqpdyp5g5tumz",
  ),
  CryptoCurrency.bch: (
    type: WalletType.bitcoinCash,
    address: "bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a",
  ),
  CryptoCurrency.doge: (type: WalletType.dogecoin, address: "DH5yaieqoZN36fDVciNyRueRGvGLR3mr7L"),
};

class _Settings extends Fake implements SettingsStore {
  @override
  int get customBitcoinFeeRate => 1;

  @override
  TransactionPriority? getPriority(WalletType walletType, {int? chainId}) =>
      bitcoin!.getMediumTransactionPriority();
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
  required String to,
  required String memo,
  String amount = "200000000",
}) => {
  "family": "utxo",
  "mode": "payment-with-memo",
  "to": to,
  "amount": {"display": "2", "baseUnits": amount},
  "memo": memo,
  "gasRate": null,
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
}) => PegarouteTrade(
  execution: PegarouteSwapExecution(
    family: "utxo",
    mode: "payment-with-memo",
    to: to,
    amount: PegarouteTokenAmount(display: "2", baseUnits: BigInt.from(200000000)),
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
  group("createTrade memo validation", () {
    for (final entry in _utxos.entries) {
      test("accepts a memo for ${entry.key.title}", () async {
        final provider = _provider(
          mock: _mock(_execution(to: entry.value.address, memo: _memo)),
        );

        final trade =
            await provider.createTrade(request: _request(from: entry.key)) as PegarouteTrade;

        expect(trade.execution.memo, _memo);
        expect(trade.memo, _memo);
        expect(trade.fundingAddress, entry.value.address);
      });
    }

    test("rejects a memo longer than 80 UTF-8 bytes", () async {
      final memo = "é" * 41; // 82 bytes
      expect(utf8.encode(memo), hasLength(82));
      final provider = _provider(
        mock: _mock(_execution(to: pegarouteDepositAddress, memo: memo)),
      );

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.btc)),
        throwsA(predicate((e) => e.toString().contains("80 UTF-8 bytes"))),
      );
    });

    test("accepts a memo of exactly 80 UTF-8 bytes", () async {
      final memo = "m" * 80;
      final provider = _provider(
        mock: _mock(_execution(to: pegarouteDepositAddress, memo: memo)),
      );

      final trade =
          await provider.createTrade(request: _request(from: CryptoCurrency.btc)) as PegarouteTrade;
      expect(trade.memo, memo);
    });

    test("rejects a memo on ZEC", () async {
      final provider = _provider(
        mock: _mock(_execution(to: pegarouteDepositAddress, memo: _memo)),
      );

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.zec)),
        throwsA(predicate((e) => e.toString().contains("unsupported memo"))),
      );
    });

    test("rejects a memo on hardware wallets", () async {
      final provider = _provider(
        mock: _mock(_execution(to: pegarouteDepositAddress, memo: _memo)),
        hardwareWallet: true,
      );

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.btc)),
        throwsA(predicate((e) => e.toString().contains("hardware wallets"))),
      );
    });

    test("rejects LTC MWEB as a source or destination currency", () async {
      final mock = PegarouteMockProxyWrapper();
      final provider = _provider(mock: mock);
      final request = TradeRequest(
        refundAddress: "refund-address",
        payoutAddress: "payout-address",
        depositAmount: Money.parse("2", CryptoCurrency.ltcmweb),
        payoutAmount: Money.parse("500", CryptoCurrency.eth),
        isFixedRate: false,
      );

      await expectLater(
        provider.createTrade(request: request),
        throwsA(predicate((e) => e.toString().contains("Litecoin MWEB"))),
      );
      expect(mock.requests, isEmpty);
    });

    test("rejects an execution to a Litecoin MWEB address", () async {
      final provider = _provider(
        mock: _mock(_execution(to: "ltcmweb1qzwdt09dgr5nle2fkv7h5s6axgjqpdyp5g5tumz", memo: _memo)),
      );

      await expectLater(
        provider.createTrade(request: _request(from: CryptoCurrency.ltc)),
        throwsA(predicate((e) => e.toString().contains("Litecoin MWEB"))),
      );
    });
  });

  group("createTransaction memo deposits", () {
    for (final entry in _utxos.entries) {
      test(
        "builds an exact non-send-all ${entry.key.title} output through TransactionService",
        () async {
          final currency = entry.key;
          final wallet = _FakeWallet(type: entry.value.type, currency: currency);
          final settings = _Settings();
          final appStore = _FakeAppStore(wallet: wallet, settingsStore: settings);
          final selection = SpecificCoinSelection(["utxo-1"]);
          final service = TransactionService(appStore: appStore);
          final provider = _provider(
            mock: _mock(_execution(to: entry.value.address, memo: _memo)),
            transactionService: service,
            appStore: appStore,
            fiatConversionStore: _FakeFiatConversionStore(),
          );

          final trade =
              await provider.createTrade(request: _request(from: currency)) as PegarouteTrade;
          final tx = await provider.createTransaction(wallet, trade, coinSelection: selection);

          expect(tx, isA<PendingTransaction>());
          final credentials = wallet.credentials!;
          final outputs = (credentials as dynamic).outputs as List<dynamic>;
          final output = outputs.single as dynamic;
          expect(output.address, entry.value.address);
          expect(output.memo, _memo);
          expect(output.cryptoAmount, Money.parse("2", currency));
          expect(output.sendAll, isFalse);
          expect((credentials as dynamic).coinTypeToSpendFrom, UnspentCoinType.nonMweb);
          expect((credentials as dynamic).coinSelection, same(selection));
        },
      );
    }

    test("encodes a hex-looking memo so the builder writes the original UTF-8 bytes", () async {
      const memo = "1234";
      final wallet = _FakeWallet(type: WalletType.bitcoin, currency: CryptoCurrency.btc);
      final appStore = _FakeAppStore(wallet: wallet, settingsStore: _Settings());
      final service = TransactionService(appStore: appStore);
      final provider = _provider(
        mock: _mock(_execution(to: pegarouteDepositAddress, memo: memo)),
        transactionService: service,
        appStore: appStore,
        fiatConversionStore: _FakeFiatConversionStore(),
      );

      final trade =
          await provider.createTrade(request: _request(from: CryptoCurrency.btc)) as PegarouteTrade;
      await provider.createTransaction(wallet, trade);

      final credentials = wallet.credentials;
      final outputs = (credentials as dynamic).outputs as List<dynamic>;
      expect((outputs.single as dynamic).memo, "31323334");
    });

    test("rejects a memo on an excluded coin without building a transaction", () async {
      final wallet = _FakeWallet(type: WalletType.zcash, currency: CryptoCurrency.zec);
      final provider = _provider(mock: PegarouteMockProxyWrapper());

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(from: CryptoCurrency.zec, to: "t1${"A" * 33}", memo: _memo),
        ),
        throwsA(predicate((e) => e.toString().contains("unsupported memo"))),
      );
      expect(wallet.credentials, isNull);
    });

    test("rejects a memo on hardware wallets in createTransaction", () async {
      final wallet = _FakeWallet(
        type: WalletType.bitcoin,
        currency: CryptoCurrency.btc,
        isHardwareWallet: true,
      );
      final provider = _provider(mock: PegarouteMockProxyWrapper());

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(from: CryptoCurrency.btc, to: pegarouteDepositAddress, memo: _memo),
        ),
        throwsA(predicate((e) => e.toString().contains("hardware wallets"))),
      );
      expect(wallet.credentials, isNull);
    });

    test("rejects a Litecoin MWEB destination address in createTransaction", () async {
      final wallet = _FakeWallet(type: WalletType.litecoin, currency: CryptoCurrency.ltc);
      final provider = _provider(mock: PegarouteMockProxyWrapper());

      await expectLater(
        provider.createTransaction(
          wallet,
          _manualTrade(
            from: CryptoCurrency.ltc,
            to: "ltcmweb1qzwdt09dgr5nle2fkv7h5s6axgjqpdyp5g5tumz",
            memo: _memo,
          ),
        ),
        throwsA(predicate((e) => e.toString().contains("Litecoin MWEB"))),
      );
      expect(wallet.credentials, isNull);
    });
  });
}
