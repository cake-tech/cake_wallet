import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/swapsxyz/swapsxyz_api_schema.dart";
import "package:cake_wallet/exchange/provider/swapsxyz/swapsxyz_exchange_provider.dart";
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

const _usdt = "0xdac17f958d2ee523a2206206994597c13d831ec7";
const _otherToken = "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48";
const _router = "0x1b6257cae4192e62b629efca21771be3d759183d";
const _required = 1000000;
const _native = "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";
const _transferData = "0xa9059cbb0000000000000000000000000000000000000000000000000000000000000000";
const _swapAndExecuteData = "0x9be111d10000000000000000000000000000000000000000000000000000000000000000";

void main() {
  late EVM? realEvm;

  setUpAll(() => S.current = S());
  setUp(() => realEvm = evm);
  tearDown(() => evm = realEvm);

  Future<(PendingTransaction?, _FakeEvm)> createTransaction({
    required String token,
    required int allowance,
    String routerData = _swapAndExecuteData,
    WalletType walletType = WalletType.ethereum,
    int? tokenBalance = _required,
    int routerValue = 0,
    int ethBalance = 0,
  }) async {
    final chain = _FakeEvm(token: token, allowance: BigInt.from(allowance));
    evm = chain;

    final provider = SwapsXyzExchangeProvider(settingsStore: _Settings());
    final tx = await provider.createTransaction(
      _FakeWallet(walletType, token: token, tokenBalance: tokenBalance, ethBalance: ethBalance),
      _trade(token, routerData: routerData, value: routerValue),
    );
    return (tx, chain);
  }

  Future<(PendingTransaction, _FakeEvm)> createSwap({
    required String token,
    required int allowance,
  }) async {
    final (tx, chain) = await createTransaction(token: token, allowance: allowance);
    return (tx!, chain);
  }

  test("an approval is signed for the confirmation but not sent until commit", () async {
    final (tx, chain) = await createSwap(token: _otherToken, allowance: 0);

    expect(chain.log, ["sign approve $_required"]);
    expect(tx.fee, _FakeTx.approvalFee);

    await tx.commit();

    expect(chain.log, [
      "sign approve $_required",
      "send approve $_required",
      "sign swap",
      "send swap",
    ]);
    expect(tx.evmTxHashFromRawHex, "hash of swap");
    expect(tx.fee, _FakeTx.swapFee);
  });

  test("usdt is reset to 0 and re-approved, all after commit", () async {
    final (tx, chain) = await createSwap(token: _usdt, allowance: 5);

    expect(chain.log, ["sign approve 0"]);

    await tx.commit();

    expect(chain.log, [
      "sign approve 0",
      "send approve 0",
      "sign approve $_required",
      "send approve $_required",
      "sign swap",
      "send swap",
    ]);
    expect(tx.evmTxHashFromRawHex, "hash of swap");
  });

  test("with enough allowance the swap is returned unsent", () async {
    final (tx, chain) = await createSwap(token: _otherToken, allowance: _required);

    expect(chain.log, ["sign swap"]);
    expect(tx.evmTxHashFromRawHex, "hash of swap");
  });

  for (final routerData in ["", "0x"]) {
    test("a deposit address route (data \"$routerData\") is left to the regular send", () async {
      final (tx, chain) = await createTransaction(
        token: _otherToken,
        allowance: 0,
        routerData: routerData,
      );

      expect(tx, isNull);
      expect(chain.log, isEmpty);
    });
  }

  for (final (name, routerData) in [
    ("swap", _swapAndExecuteData),
    ("direct transfer", _transferData),
  ]) {
    test("a $name with too little token balance fails before anything is signed", () async {
      final (chain, error) = await _capture(
        () => createTransaction(
          token: _otherToken,
          allowance: 0,
          routerData: routerData,
          tokenBalance: _required - 1,
        ),
      );

      expect(error, isA<TransactionGenerationException>());
      expect(chain.log, isEmpty);
    });
  }

  test("a token missing from the wallet fails before anything is signed", () async {
    final (chain, error) = await _capture(
      () => createTransaction(token: _otherToken, allowance: 0, tokenBalance: null),
    );

    expect(error, isA<TransactionGenerationException>());
    expect(chain.log, isEmpty);
  });

  test("a router value above the native balance fails before anything is signed", () async {
    final (chain, error) = await _capture(
      () => createTransaction(
        token: _otherToken,
        allowance: 0,
        routerValue: 10,
        ethBalance: 9,
      ),
    );

    expect(error, isA<TransactionGenerationException>());
    expect(chain.log, isEmpty);
  });

  test("a native source is checked against the router value only", () async {
    final (tx, chain) = await createTransaction(
      token: _native,
      allowance: _required,
      tokenBalance: null,
      routerValue: 10,
      ethBalance: 10,
    );

    expect(tx, isNotNull);
    expect(chain.log, ["sign swap"]);
  });

  test("an alt-vm source wallet is left to the regular send", () async {
    final (tx, chain) = await createTransaction(
      token: _otherToken,
      allowance: 0,
      routerData: "",
      walletType: WalletType.bitcoin,
    );

    expect(tx, isNull);
    expect(chain.log, isEmpty);
  });

  test("calldata a non-evm wallet can't send is refused, not dropped", () async {
    await expectLater(
      createTransaction(token: _otherToken, allowance: 0, walletType: WalletType.bitcoin),
      throwsA(isA<Exception>()),
    );
  });
}

Future<(_FakeEvm, Object?)> _capture(Future<Object?> Function() run) async {
  try {
    await run();
    return (evm as _FakeEvm, null);
  } catch (e) {
    return (evm as _FakeEvm, e);
  }
}

SwapsXyzTrade _trade(String token, {required String routerData, int value = 0}) => SwapsXyzTrade(
  vmId: SwapsXyzVmId.evm,
  needToRegister: false,
  sourceTokenAddress: token,
  sourceTokenDecimals: 6,
  sourceTokenAmountRaw: "$_required",
  requiresTokenApproval: true,
  fundingAddress: _router,
  state: TradeState.created,
  depositAmount: Money.parse("1", CryptoCurrency.usdterc20),
  payoutAmount: Money.parse("0.0005", CryptoCurrency.eth),
  id: "swaps-xyz-tx-id",
  provider: ExchangeProviderDescription.swapsXyz,
  payoutAddress: "payout-address",
  refundAddress: "refund-address",
  routerData: routerData,
  routerValue: "$value",
);

class _FakeEvm implements EVM {
  _FakeEvm({required this.token, required this.allowance});

  final String token;
  BigInt allowance;

  final List<String> log = [];

  @override
  Future<bool> isApprovalRequired(
    WalletBase wallet,
    String tokenContract,
    String spender,
    BigInt requiredAmount,
  ) async => allowance < requiredAmount;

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
    if (token == _usdt && allowance > BigInt.zero && amount.amount > BigInt.zero) {
      throw StateError("usdt approval signed before the allowance was reset");
    }

    log.add("sign approve ${amount.amount}");
    return _FakeTx(
      "approve ${amount.amount}",
      log,
      fee: _FakeTx.approvalFee,
      onSent: () => allowance = amount.amount,
    );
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
    if (sourceTokenAmount != null && allowance < sourceTokenAmount) {
      throw StateError("swap signed before its allowance was on-chain");
    }

    log.add("sign swap");
    return _FakeTx("swap", log, fee: _FakeTx.swapFee);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not faked on _FakeEvm");
}

class _FakeTx with PendingTransaction {
  _FakeTx(this.name, this._log, {required this.fee, this.onSent});

  static final approvalFee = Money.parse("0.001", CryptoCurrency.eth);
  static final swapFee = Money.parse("0.004", CryptoCurrency.eth);

  final String name;
  final List<String> _log;
  final void Function()? onSent;

  @override
  final Money fee;

  @override
  String get id => name;

  @override
  Money get amount => Money.zero(CryptoCurrency.eth);

  @override
  String get amountFormatted => "0";

  @override
  String get hex => name;

  @override
  String? get evmTxHashFromRawHex => "hash of $name";

  @override
  Future<void> commit() async {
    _log.add("send $name");
    onSent?.call();
  }

  @override
  Future<Map<String, String>> commitUR() => throw UnimplementedError();
}

class _FakeWallet implements WalletBase {
  _FakeWallet(this.type, {required String token, int? tokenBalance, int ethBalance = 0})
    : balance = ObservableMap.of(<CryptoCurrency, Balance>{
        CryptoCurrency.eth: _FakeBalance(Money(BigInt.from(ethBalance), CryptoCurrency.eth)),
        if (tokenBalance != null) ..._tokenBalance(token, tokenBalance),
      });

  static Map<CryptoCurrency, Balance> _tokenBalance(String contract, int amount) {
    final token = Erc20Token(
      name: "Token",
      symbol: "TKN",
      contractAddress: contract,
      decimal: 6,
      enabled: true,
    );
    return {token: _FakeBalance(Money(BigInt.from(amount), token))};
  }

  @override
  final WalletType type;

  @override
  int? get chainId => 1;

  @override
  CryptoCurrency get currency => CryptoCurrency.eth;

  @override
  final ObservableMap<CryptoCurrency, Balance> balance;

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
