import "dart:convert";

import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_api_schema.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/solana/solana.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _base64Bytes = "AQIDBA==";
const _expectedBytes = [1, 2, 3, 4];
const _solanaVault = "1nc1nerator11111111111111111111111111111111";
const _signature = "5VERv8NMvzbJMEkV8xnrLkEaWRtSz9CosKDYjCJjBRnb";

class _FakeSolanaFacade extends Fake implements Solana {
  final List<({WalletBase wallet, List<int> bytes, Money amount, String destinationAddress})>
      calls = [];
  PendingTransaction? pending;

  @override
  Future<PendingTransaction> signAndPrepareSerializedTransaction(
    WalletBase wallet,
    List<int> bytes, {
    required Money amount,
    required String destinationAddress,
  }) async {
    calls.add((
      wallet: wallet,
      bytes: List<int>.unmodifiable(bytes),
      amount: amount,
      destinationAddress: destinationAddress,
    ));
    return pending ?? _FakePendingTransaction(_signature);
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
  WalletType get type => WalletType.solana;

  @override
  CryptoCurrency get currency => CryptoCurrency.sol;
}

PegarouteExchangeProvider _provider(MockProxyWrapper mock, {bool hardwareWallet = false}) =>
    PegarouteExchangeProvider(
      description: ExchangeProviderDescription.pegaroute,
      routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
      isHardwareWallet: () => hardwareWallet,
      proxyWrapper: mock,
  apiKey: pegarouteTestApiKey,
    );

TradeRequest _request({CryptoCurrency from = CryptoCurrency.sol}) => TradeRequest(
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
  String? serialized = _base64Bytes,
  String? memo,
  String? to,
  Map<String, dynamic>? amount,
}) => {
  "family": "solana",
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

PegarouteTrade _manualTrade({
  String? serialized = _base64Bytes,
  String? memo,
  String? to,
  String fundingAddress = "refund-address",
  CryptoCurrency from = CryptoCurrency.sol,
}) => PegarouteTrade(
  execution: PegarouteSwapExecution(
    family: "solana",
    mode: "serialized-tx",
    serializedTransaction: serialized,
    memo: memo,
    to: to,
  ),
  state: TradeState.created,
  depositAmount: Money.parse("2", from),
  payoutAmount: Money.parse("500", CryptoCurrency.eth),
  id: pegarouteSwapId,
  provider: ExchangeProviderDescription.pegaroute,
  fundingAddress: fundingAddress,
  payoutAddress: "payout-address",
  refundAddress: "refund-address",
  routerData: "",
  routerValue: "",
);

void main() {
  late _FakeSolanaFacade fakeSolana;
  late Solana? realSolana;

  setUp(() {
    realSolana = solana;
    fakeSolana = _FakeSolanaFacade();
    solana = fakeSolana;
  });

  tearDown(() => solana = realSolana);

  test("accepts solana:serialized-tx and signs the decoded base64 bytes unchanged", () async {
    final provider = _provider(_mock(_serializedExecution()));
    final wallet = _FakeWallet();

    final trade =
        await provider.createTrade(request: _request()) as PegarouteTrade;
    final pending = await provider.createTransaction(wallet, trade);

    expect(trade.execution.family, "solana");
    expect(trade.execution.mode, "serialized-tx");
    expect(trade.fundingAddress, "");
    expect(pending, isNotNull);
    expect(pending!.id, _signature);
    final call = fakeSolana.calls.single;
    expect(call.wallet, same(wallet));
    expect(call.bytes, _expectedBytes);
    expect(call.amount, trade.depositAmount);
    expect(call.destinationAddress, trade.payoutAddress);
  });

  test("uses execution.to as destinationAddress when the execution provides one", () async {
    final provider = _provider(_mock(_serializedExecution(to: _solanaVault)));
    final trade =
        await provider.createTrade(request: _request()) as PegarouteTrade;

    await provider.createTransaction(_FakeWallet(), trade);

    expect(fakeSolana.calls.single.destinationAddress, _solanaVault);
  });

  test("rejects invalid base64", () async {
    final provider = _provider(_mock(_serializedExecution(serialized: "not base64!")));
    final trade =
        await provider.createTrade(request: _request()) as PegarouteTrade;

    await expectLater(
      provider.createTransaction(_FakeWallet(), trade),
      throwsA(predicate((e) => e.toString().contains("base64"))),
    );
    expect(fakeSolana.calls, isEmpty);
  });

  test("rejects a non-SOL source", () async {
    final provider = _provider(_mock(_serializedExecution()));

    await expectLater(
      provider.createTrade(request: _request(from: CryptoCurrency.btc)),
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

  test("validates an execution amount and recipient when present", () async {
    final provided = _serializedExecution(
      to: _solanaVault,
      amount: {"display": "2", "baseUnits": "2000000000"},
    );
    final accepted = await _provider(_mock(provided)).createTrade(request: _request());
    expect(accepted, isA<PegarouteTrade>());

    final wrongAmount = _serializedExecution(
      amount: {"display": "1", "baseUnits": "1000000000"},
    );
    await expectLater(
      _provider(_mock(wrongAmount)).createTrade(request: _request()),
      throwsA(predicate((e) => e.toString().contains("does not match"))),
    );

    final wrongRecipient = _serializedExecution(to: pegarouteDepositAddress);
    await expectLater(
      _provider(_mock(wrongRecipient)).createTrade(request: _request()),
      throwsA(predicate((e) => e.toString().contains("not valid for SOL"))),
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
    expect(fakeSolana.calls, isEmpty);
  });

  test("registers the pending transaction's ID as the swap hash", () async {
    final mock = _mock(_serializedExecution());
    final provider = _provider(mock);
    final trade = await provider.createTrade(request: _request()) as PegarouteTrade;
    fakeSolana.pending = _FakePendingTransaction(_signature);

    final pending = await provider.createTransaction(_FakeWallet(), trade);
    await pending!.commit();
    final registered = await provider.registerTransaction(trade, pending.id);

    final body =
        jsonDecode(mock.requestsTo("/swap/$pegarouteSwapId/txhash").single.body!)
            as Map<String, dynamic>;
    expect(body["txHash"], _signature);
    expect(registered.txId, _signature);
    expect(registered.state, TradeState.confirming);
  });

  test("uses trade.payoutAddress when a manual trade has no execution recipient", () async {
    final provider = _provider(PegarouteMockProxyWrapper());
    final trade = _manualTrade(serialized: base64Encode(_expectedBytes));

    await provider.createTransaction(_FakeWallet(), trade);

    expect(fakeSolana.calls.single.bytes, _expectedBytes);
    expect(fakeSolana.calls.single.destinationAddress, trade.payoutAddress);
    expect(fakeSolana.calls.single.amount, trade.depositAmount);
  });
}
