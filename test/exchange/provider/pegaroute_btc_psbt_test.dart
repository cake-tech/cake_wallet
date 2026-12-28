import "dart:async";
import "dart:convert";

import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/new-ui/services/transaction_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/view_model/send/output.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _psbtHex = "70736274ff010203040506";
final _txId = List.filled(64, "a").join();

class _FakeBitcoinFacade extends Fake implements Bitcoin {
  final List<
    ({
      WalletBase wallet,
      String psbt,
      String? expectedAddress,
      Money expectedAmount,
      CoinSelection coinSelection,
    })
  >
  calls = [];
  PendingTransaction? pending;
  Exception? error;

  @override
  Future<PendingTransaction> signAndPrepareExternalPsbt(
    Object wallet,
    String psbt, {
    required Money expectedAmount,
    String? expectedAddress,
    CoinSelection coinSelection = const AllCoinSelection(),
  }) async {
    calls.add((
      wallet: wallet as WalletBase,
      psbt: psbt,
      expectedAddress: expectedAddress,
      expectedAmount: expectedAmount,
      coinSelection: coinSelection,
    ));
    if (error != null) {
      throw error!;
    }
    return pending ?? _FakePendingTransaction(_txId);
  }
}

class _FakePendingTransaction extends Fake implements PendingTransaction {
  _FakePendingTransaction(this.id);

  @override
  final String id;

  @override
  Future<void> commit() async {}
}

class _FakeWallet extends Fake implements WalletBase {
  _FakeWallet({this.isHardwareWallet = false});

  @override
  final bool isHardwareWallet;

  @override
  WalletType get type => WalletType.bitcoin;

  @override
  CryptoCurrency get currency => CryptoCurrency.btc;
}

class _FakeAppStore extends Fake implements AppStore {}

class _FakeFiatConversionStore extends Fake implements FiatConversionStore {}

class _FakeTransactionService extends Fake implements TransactionService {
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
    return _FakePendingTransaction(_txId);
  }
}

PegarouteExchangeProvider _provider(
  MockProxyWrapper mock, {
  bool hardwareWallet = false,
  TransactionService? transactionService,
  AppStore? appStore,
  FiatConversionStore? fiatConversionStore,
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

TradeRequest _request({CryptoCurrency from = CryptoCurrency.btc}) => TradeRequest(
  refundAddress: "refund-address",
  payoutAddress: "payout-address",
  depositAmount: Money.parse("2", from),
  payoutAmount: Money.parse("500", CryptoCurrency.eth),
  isFixedRate: false,
);

String _quote() => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [
    {
      "provider": "squid",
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

Map<String, dynamic> _serializedExecution({
  String? serialized = _psbtHex,
  String? memo,
  String? to,
  Map<String, dynamic>? amount,
}) => {
  "family": "utxo",
  "mode": "serialized-tx",
  "serializedTransaction": ?serialized,
  "minOut": null,
  "memo": ?memo,
  "to": ?to,
  "amount": ?amount,
};

String _swap(Map<String, dynamic> execution) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {"provider": "squid", "expectedOutput": "500", "estimatedTimeSeconds": 120},
  "execution": execution,
  "provider": {"name": "squid", "referenceId": null, "details": null},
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

void main() {
  late _FakeBitcoinFacade fakeBitcoin;
  late Bitcoin? realBitcoin;

  setUp(() {
    realBitcoin = bitcoin;
    fakeBitcoin = _FakeBitcoinFacade();
    bitcoin = fakeBitcoin;
  });

  tearDown(() => bitcoin = realBitcoin);

  test("accepts utxo:serialized-tx and passes the hex unchanged with expectedAddress null", () async {
    final provider = _provider(_mock(_serializedExecution()));
    final wallet = _FakeWallet();

    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;
    final pending = await provider.createTransaction(wallet, trade);

    expect(trade.execution.family, "utxo");
    expect(trade.execution.mode, "serialized-tx");
    expect(trade.fundingAddress, "");
    expect(pending, isNotNull);
    expect(pending!.id, _txId);
    final call = fakeBitcoin.calls.single;
    expect(call.wallet, same(wallet));
    expect(call.psbt, _psbtHex);
    expect(call.expectedAmount, trade.depositAmount);
    expect(call.expectedAddress, isNull);
  });

  test("passes execution.to as expectedAddress when provided", () async {
    final provider = _provider(_mock(_serializedExecution(to: pegarouteDepositAddress)));
    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;

    await provider.createTransaction(_FakeWallet(), trade);

    expect(trade.fundingAddress, pegarouteDepositAddress);
    expect(fakeBitcoin.calls.single.expectedAddress, pegarouteDepositAddress);
  });

  test("passes the coin selection of the user to the PSBT signer", () async {
    final provider = _provider(_mock(_serializedExecution()));
    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;
    final selection = SpecificCoinSelection(const ["coin-1"]);

    await provider.createTransaction(_FakeWallet(), trade, coinSelection: selection);

    expect(fakeBitcoin.calls.single.coinSelection, same(selection));
  });

  test("validates optional amount and recipient when present", () async {
    final accepted = await _provider(
      _mock(_serializedExecution(
        to: pegarouteDepositAddress,
        amount: {"display": "2", "baseUnits": "200000000"},
      )),
    ).createTrade(request: _request());
    expect(accepted, isA<PegarouteTrade>());

    await expectLater(
      _provider(
        _mock(_serializedExecution(
          amount: {"display": "1", "baseUnits": "100000000"},
        )),
      ).createTrade(request: _request()),
      throwsA(predicate((e) => e.toString().contains("does not match"))),
    );
    await expectLater(
      _provider(_mock(_serializedExecution(to: "not-a-bitcoin-address")))
          .createTrade(request: _request()),
      throwsA(predicate((e) => e.toString().contains("not valid for BTC"))),
    );
  });

  test("rejects a non-BTC UTXO source", () async {
    final provider = _provider(_mock(_serializedExecution()));

    await expectLater(
      provider.createTrade(request: _request(from: CryptoCurrency.ltc)),
      throwsA(predicate((e) => e.toString().contains("Unexpected Pegaroute execution"))),
    );
  });

  test("rejects a non-null memo", () async {
    final provider = _provider(_mock(_serializedExecution(memo: "1234")));

    await expectLater(
      provider.createTrade(request: _request()),
      throwsA(predicate((e) => e.toString().contains("memo"))),
    );
  });

  test("rejects an empty serializedTransaction", () async {
    final provider = _provider(_mock(_serializedExecution(serialized: null)));

    await expectLater(
      provider.createTrade(request: _request()),
      throwsA(predicate((e) => e.toString().contains("empty"))),
    );
  });

  test("rejects hardware wallets", () async {
    final execution = _serializedExecution();
    await expectLater(
      _provider(_mock(execution), hardwareWallet: true).createTrade(request: _request()),
      throwsA(predicate((e) => e.toString().contains("hardware wallets"))),
    );

    final provider = _provider(_mock(execution));
    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;
    await expectLater(
      provider.createTransaction(_FakeWallet(isHardwareWallet: true), trade),
      throwsA(predicate((e) => e.toString().contains("hardware wallets"))),
    );
    expect(fakeBitcoin.calls, isEmpty);
  });

  test("registers the pending transaction's txid as the swap hash", () async {
    final mock = _mock(_serializedExecution());
    final provider = _provider(mock);
    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;
    fakeBitcoin.pending = _FakePendingTransaction(_txId);

    final pending = await provider.createTransaction(_FakeWallet(), trade);
    await pending!.commit();
    final registered = await provider.registerTransaction(trade, pending.id);

    final body =
        jsonDecode(mock.requestsTo("/swap/$pegarouteSwapId/txhash").single.body!)
            as Map<String, dynamic>;
    expect(body["txHash"], _txId);
    expect(registered.txId, _txId);
    expect(registered.state, TradeState.confirming);
  });

  test("rejected PSBT keeps the user message and logs the reason", () async {
    fakeBitcoin.error = Exception("psbt rejected reason");
    final provider = _provider(_mock(_serializedExecution()));
    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;
    final logs = <String>[];
    Object? caught;

    await runZoned(
      () async {
        try {
          await provider.createTransaction(_FakeWallet(), trade);
        } catch (e) {
          caught = e;
        }
      },
      zoneSpecification: ZoneSpecification(
        print: (_, parent, zone, line) => logs.add(line),
      ),
    );

    expect(
      caught?.toString(),
      "Pegaroute could not build the exact quoted amount. Refresh the quote and try again.",
    );
    expect(
      logs.any((line) =>
          line.contains("Pegaroute Bitcoin PSBT rejected:") &&
          line.contains("psbt rejected reason")),
      isTrue,
    );
    expect(logs.every((line) => !line.contains(_psbtHex)), isTrue);
  });

  test("plain BTC deposits build an explicit exact non-send-all output", () async {
    final service = _FakeTransactionService();
    final provider = _provider(
      _mock({
        "family": "utxo",
        "mode": "payment-with-memo",
        "to": pegarouteDepositAddress,
        "amount": {"display": "2", "baseUnits": "200000000"},
        "memo": null,
        "gasRate": null,
      }),
      transactionService: service,
      appStore: _FakeAppStore(),
      fiatConversionStore: _FakeFiatConversionStore(),
    );
    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;
    final selection = SpecificCoinSelection(["utxo-1"]);

    final pending = await provider.createTransaction(
      _FakeWallet(),
      trade,
      coinSelection: selection,
    );

    expect(pending, isNotNull);
    final output = service.outputs!.single;
    expect(output.address, pegarouteDepositAddress);
    expect(output.cryptoAmountMoney, Money.parse("2", CryptoCurrency.btc));
    expect(output.sendAll, isFalse);
    expect(service.coinTypeToSpendFrom, UnspentCoinType.nonMweb);
    expect(service.coinSelection, same(selection));
    expect(fakeBitcoin.calls, isEmpty);
  });
}
