import "dart:convert";

import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/oneinch/oneinch_exchange_provider.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "fakes.dart";
import "mock_proxy_wrapper.dart";

const _native = "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";
const _usdc = "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48";
const _router = "0x111111125421ca6dc452d289314280a0f8842a65";
const _calldata = "0x07ed2379";

final _twoEth = Money.parse("2", CryptoCurrency.eth);
final _usdcToken = Erc20Token(
  name: "USD Coin",
  symbol: "USDC",
  contractAddress: _usdc,
  decimal: 6,
  tag: "ETH",
);
final _fourHundredUsdc = Money.parse("400", _usdcToken);

void main() {
  late EVM? realEvm;
  late _FakeEvm chain;
  late _OneInchApi api;
  late OneInchExchangeProvider provider;

  setUpAll(() => S.current = const S());

  setUp(() {
    realEvm = evm;
    evm = chain = _FakeEvm();
    api = _OneInchApi();
    provider = OneInchExchangeProvider(settingsStore: _Settings(), proxyWrapper: api);
  });

  tearDown(() => evm = realEvm);

  TradeRequest request(Money deposit, Money payout) => TradeRequest(
    refundAddress: "wallet-address",
    payoutAddress: "payout-address",
    depositAmount: deposit,
    payoutAmount: payout,
    isFixedRate: false,
  );

  test("quotes the price of one whole unit across different decimals", () async {
    final rate = await provider.fetchRate(request(_twoEth, _fourHundredUsdc).rateRequest);

    expect(rate.rate.quote, Money.parse("200", _usdcToken));
    expect(api.requests.single.path, "/swap/v6.1/1/quote");
    expect(api.requests.single.query, {
      "src": _native,
      "dst": _usdc,
      "amount": "2000000000000000000",
    });
  });

  test("asks for calldata that pays the payout address and keeps it on the trade", () async {
    final trade = await provider.createTrade(request: request(_twoEth, _fourHundredUsdc));

    expect(api.requests.single.path, "/swap/v6.1/1/swap");
    expect(api.requests.single.query, {
      "src": _native,
      "dst": _usdc,
      "amount": "2000000000000000000",
      "from": "wallet-address",
      "origin": "wallet-address",
      "receiver": "payout-address",
      "slippage": "1",
      "disableEstimate": "true",
    });

    trade as RoutableTrade;
    expect(trade.fundingAddress, _router);
    expect(trade.routerData, _calldata);
    expect(trade.routerValue, "2000000000000000000");
    expect(trade.depositAmount, _twoEth);
    expect(trade.payoutAmount, _fourHundredUsdc);
    expect(trade.payoutAddress, "payout-address");
    expect(trade.state, TradeState.created);
  });

  group("createTransaction", () {
    test("an eth swap sends the calldata with the eth and needs no approval", () async {
      final trade = await provider.createTrade(request: request(_twoEth, _fourHundredUsdc));

      await provider.createTransaction(_FakeWallet(ethBalance: _twoEth), trade);

      expect(chain.log, ["sign swap to $_router with $_calldata and 2000000000000000000 wei"]);
    });

    test("a token swap approves the router for exactly the deposit, then swaps", () async {
      final trade = await provider.createTrade(request: request(_fourHundredUsdc, _twoEth));

      final tx = await provider.createTransaction(_FakeWallet(usdcBalance: 400000000), trade);

      expect(chain.log, ["sign approval of 400000000 for $_router"]);

      await tx.commit();

      expect(chain.log, [
        "sign approval of 400000000 for $_router",
        "send approval",
        "sign swap to $_router with $_calldata and 0 wei",
        "send swap",
      ]);
      expect(tx.evmTxHashFromRawHex, "hash of swap");
    });

    test("a wallet on another chain signs nothing", () async {
      final trade = await provider.createTrade(request: request(_twoEth, _fourHundredUsdc));

      expect(
        () => provider.createTransaction(_FakeWallet(chainId: 8453, ethBalance: _twoEth), trade),
        throwsA(isA<BadChainIdException>()),
      );
      expect(chain.log, isEmpty);
    });
  });

  test("reads how the swap went from the chain it was sent on", () async {
    final sent = Trade(
      id: "trade-id",
      provider: ExchangeProviderDescription.oneInch,
      state: TradeState.created,
      depositAmount: Money.parse("1", CryptoCurrency.baseEth),
      payoutAmount: Money.parse("3000", CryptoCurrency.eurcBase),
      fundingAddress: _router,
      payoutAddress: "payout-address",
      refundAddress: "wallet-address",
      txId: "0xhash",
    );

    for (final (answer, state) in [
      ('"result":{"status":"0x1"}', TradeState.completed),
      ('"result":{"status":"0x0"}', TradeState.failed),
      ('"result":null', TradeState.processing),
    ]) {
      api.answer = answer;

      expect((await provider.updateTrade(sent)).state, state);
    }

    // an rpc error also comes back as http 200
    api.answer = '"error":{"code":-32602,"message":"invalid argument 0"}';
    await expectLater(provider.updateTrade(sent), throwsException);

    expect(
      api.requestsTo("/web3/8453").map((request) => jsonDecode(request.body!)),
      List.filled(4, {
        "jsonrpc": "2.0",
        "id": 1,
        "method": "eth_getTransactionReceipt",
        "params": ["0xhash"],
      }),
    );
  });
}

class _OneInchApi extends MockProxyWrapper {
  /// The result or error 1inch's node answers every receipt request with.
  String answer = '"result":null';

  @override
  MockResponse? route(MockRequest request) {
    if (request.path == "/web3/8453") {
      return MockResponse('{"jsonrpc":"2.0","id":1,$answer}');
    }

    if (request.path == "/swap/v6.1/1/quote") {
      return MockResponse('{"dstAmount":"${_dstAmount(request)}"}');
    }

    if (request.path == "/swap/v6.1/1/swap") {
      // only a native source travels as the transaction's value
      final value = request.query["src"] == _native ? request.query["amount"] : "0";
      return MockResponse(
        '{"dstAmount":"${_dstAmount(request)}",'
        '"tx":{"to":"$_router","data":"$_calldata","value":"$value"}}',
      );
    }

    return null;
  }

  // 2 eth for 400 usdc, either way round
  String _dstAmount(MockRequest request) =>
      request.query["src"] == _native ? "400000000" : "2000000000000000000";
}

class _FakeEvm implements EVM {
  BigInt allowance = BigInt.zero;

  final List<String> log = [];

  @override
  int getChainIdByWalletType(WalletType walletType) => switch (walletType) {
    WalletType.ethereum => 1,
    WalletType.base => 8453,
    _ => throw UnimplementedError("$walletType is not faked on _FakeEvm"),
  };

  @override
  Future<bool> isApprovalRequired(
    WalletBase wallet,
    String tokenContract,
    String spender,
    BigInt requiredAmount,
  ) async => tokenContract != _native && allowance < requiredAmount;

  @override
  Future<BigInt?> getAllowance(WalletBase wallet, String tokenContract, String spender) async =>
      allowance;

  @override
  Future<PendingTransaction> createTokenApproval(
    WalletBase wallet,
    Money amount,
    String spender,
    TransactionPriority? priority, {
    bool useBlinkProtection = true,
  }) async {
    log.add("sign approval of ${amount.amount} for $spender");
    return _FakeTx("approval", log, onSent: () => allowance = amount.amount);
  }

  @override
  Future<PendingTransaction> createRawCallDataTransaction(
    WalletBase wallet,
    String to,
    String dataHex,
    Money valueWei,
    TransactionPriority? priority, {
    bool useBlinkProtection = true,
    String? sourceTokenAddress,
    BigInt? sourceTokenAmount,
  }) async {
    log.add("sign swap to $to with $dataHex and ${valueWei.amount} wei");
    return _FakeTx("swap", log);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not faked on _FakeEvm");
}

class _FakeTx with PendingTransaction {
  _FakeTx(this.id, this._log, {this.onSent});

  final List<String> _log;
  final void Function()? onSent;

  @override
  final String id;

  @override
  Money get amount => Money.zero(CryptoCurrency.eth);

  @override
  Money get fee => Money.zero(CryptoCurrency.eth);

  @override
  String get amountFormatted => "0";

  @override
  String get hex => id;

  @override
  String? get evmTxHashFromRawHex => "hash of $id";

  @override
  Future<void> commit() async {
    _log.add("send $id");
    onSent?.call();
  }

  @override
  Future<Map<String, String>> commitUR() => throw UnimplementedError();
}

class _FakeWallet implements WalletBase {
  _FakeWallet({this.chainId = 1, Money? ethBalance, int usdcBalance = 0}) {
    balance = ObservableMap.of({
      CryptoCurrency.eth: _FakeBalance(ethBalance ?? Money.zero(CryptoCurrency.eth)),
      _usdcToken: _FakeBalance(Money(BigInt.from(usdcBalance), _usdcToken)),
    });
  }

  @override
  final int? chainId;

  @override
  WalletType get type => WalletType.ethereum;

  @override
  CryptoCurrency get currency => CryptoCurrency.eth;

  @override
  late final ObservableMap<CryptoCurrency, Balance> balance;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not faked on _FakeWallet");
}

class _FakeBalance extends Balance {
  _FakeBalance(Money available) : super(available, Money.zero(available.currency));
}

class _Settings extends FakeSettingsStore {
  @override
  bool useBlinkProtection = false;

  @override
  TransactionPriority? getPriority(WalletType walletType, {int? chainId}) => null;
}
