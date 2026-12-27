import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/utils/evm_approval.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

const _usdt = "0xdac17f958d2ee523a2206206994597c13d831ec7";
const _otherToken = "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48";
const _router = "0x1b6257cae4192e62b629efca21771be3d759183d";
const _required = 1000000;

void main() {
  late EVM? realEvm;

  setUp(() => realEvm = evm);
  tearDown(() => evm = realEvm);

  Future<(PendingTransaction, _FakeEvm)> buildSwap({
    required String token,
    required int allowance,
    required int chainId,
  }) async {
    final chain = _FakeEvm(token: token, allowance: BigInt.from(allowance), chainId: chainId);
    evm = chain;
    final wallet = _FakeWallet(chainId: chainId);

    final tx = await buildApproveThenSwap(
      wallet: wallet,
      spender: _router,
      tokenContract: token,
      requiredAmount: BigInt.from(_required),
      sourceTokenDecimals: 6,
      priority: null,
      useBlinkProtection: false,
      buildSwap: () async {
        chain.log.add("sign swap");
        return _FakeTx("swap", chain.log, fee: _FakeTx.swapFee);
      },
    );
    return (tx, chain);
  }

  test("an approval is signed for the confirmation but not sent until commit", () async {
    final (tx, chain) = await buildSwap(token: _otherToken, allowance: 0, chainId: 1);

    expect(tx, isA<ApproveThenSwapTransaction>());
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

  test("no approval is built when the allowance is already enough", () async {
    final (tx, chain) = await buildSwap(token: _otherToken, allowance: _required, chainId: 1);

    expect(tx, isNot(isA<ApproveThenSwapTransaction>()));
    expect(chain.log, ["sign swap"]);
    expect(tx.evmTxHashFromRawHex, "hash of swap");
  });

  test("USDT on Ethereum mainnet resets allowance to 0 before approving", () async {
    final (tx, chain) = await buildSwap(token: _usdt, allowance: 5, chainId: 1);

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

  for (final (name, token, chainId) in [
    ("USDT on another chain", _usdt, 137),
    ("another token on mainnet", _otherToken, 1),
  ]) {
    test("$name does not reset the allowance", () async {
      final (tx, chain) = await buildSwap(token: token, allowance: 5, chainId: chainId);

      expect(chain.log, ["sign approve $_required"]);

      await tx.commit();

      expect(chain.log, [
        "sign approve $_required",
        "send approve $_required",
        "sign swap",
        "send swap",
      ]);
    });
  }

  test("waitForApprovalUpdate succeeds once the allowance reaches the target", () async {
    final chain = _FakeEvm(
      token: _otherToken,
      allowance: BigInt.zero,
      chainId: 1,
      allowanceResults: [BigInt.zero, BigInt.from(_required)],
    );
    evm = chain;

    final ok = await waitForApprovalUpdate(
      wallet: _FakeWallet(chainId: 1),
      tokenContract: _otherToken,
      spender: _router,
      requiredAmount: BigInt.from(_required),
      pollInterval: Duration.zero,
      maxAttempts: 3,
    );

    expect(ok, isTrue);
    expect(chain.allowanceCalls, 2);
  });

  test("waitForApprovalUpdate times out when the allowance never reaches the target", () async {
    final chain = _FakeEvm(
      token: _otherToken,
      allowance: BigInt.zero,
      chainId: 1,
      allowanceResults: [BigInt.zero],
    );
    evm = chain;

    final ok = await waitForApprovalUpdate(
      wallet: _FakeWallet(chainId: 1),
      tokenContract: _otherToken,
      spender: _router,
      requiredAmount: BigInt.from(_required),
      pollInterval: Duration.zero,
      maxAttempts: 2,
    );

    expect(ok, isFalse);
    expect(chain.allowanceCalls, 2);
  });
}

class _FakeEvm implements EVM {
  _FakeEvm({
    required this.token,
    required this.allowance,
    required this.chainId,
    this.allowanceResults,
  });

  final String token;
  BigInt allowance;
  final int chainId;
  final List<BigInt?>? allowanceResults;
  int allowanceCalls = 0;

  final List<String> log = [];

  @override
  Future<bool> isApprovalRequired(
    WalletBase wallet,
    String tokenContract,
    String spender,
    BigInt requiredAmount,
  ) async => allowance < requiredAmount;

  @override
  Future<BigInt?> getAllowance(WalletBase wallet, String tokenContract, String spender) async {
    allowanceCalls++;
    final results = allowanceResults;
    if (results == null) {
      return allowance;
    }
    return results[(allowanceCalls - 1).clamp(0, results.length - 1)];
  }

  @override
  Future<PendingTransaction> createTokenApproval(
    WalletBase wallet,
    Money amount,
    String spender,
    TransactionPriority? priority, {
    bool useBlinkProtection = true,
  }) async {
    if (wallet.chainId == 1 &&
        token == _usdt &&
        allowance > BigInt.zero &&
        amount.amount > BigInt.zero) {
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
  _FakeWallet({required this.chainId})
    : balance = ObservableMap.of(<CryptoCurrency, Balance>{
        CryptoCurrency.eth: _FakeBalance(Money.zero(CryptoCurrency.eth)),
      });

  @override
  final int? chainId;

  @override
  final ObservableMap<CryptoCurrency, Balance> balance;

  @override
  WalletType get type => WalletType.ethereum;

  @override
  CryptoCurrency get currency => CryptoCurrency.eth;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not faked on _FakeWallet");
}

class _FakeBalance extends Balance {
  _FakeBalance(Money available) : super(available, Money.zero(available.currency));
}
