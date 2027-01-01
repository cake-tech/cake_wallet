import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_max_amount.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_control_wallet.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

class _FakeEvm extends Fake implements EVM {
  String? fee = "1000000000000000";

  @override
  String? getEVMNativeEstimatedFee(WalletBase wallet) => fee;

  @override
  bool hasPriorityFee(int chainId) => chainId != 42161 && chainId != 4663;
}

class _FakeWallet extends Fake implements WalletBase {
  _FakeWallet({this.failFeeUpdate = false, this.chainId = 1});

  final bool failFeeUpdate;

  @override
  final int? chainId;

  bool feesUpdated = false;
  final List<int?> priorities = [];

  @override
  Future<void> updateEstimatedFeesParams(TransactionPriority? priority) async {
    if (failFeeUpdate) {
      throw StateError("Offline fee failure");
    }
    feesUpdated = true;
    priorities.add(priority?.raw);
  }
}

class _FakeUtxoWallet extends Fake implements WalletBase, CoinControlWallet {
  _FakeUtxoWallet({required this.type});

  @override
  final WalletType type;

  Money? estimate;
  TransactionPriority? receivedPriority;
  UnspentCoinType? receivedCoinType;
  int? receivedCustomFeeRate;

  @override
  Future<Money> estimateSendAllAmount({
    required TransactionPriority priority,
    CoinSelection selection = const AllCoinSelection(),
    UnspentCoinType coinType = UnspentCoinType.any,
    int? customFeeRate,
  }) async {
    receivedPriority = priority;
    receivedCoinType = coinType;
    receivedCustomFeeRate = customFeeRate;
    return estimate!;
  }
}

const _priority = EVMChainTransactionPriority.medium;

void main() {
  late EVM? realEvm;
  late _FakeEvm facade;

  setUp(() {
    realEvm = evm;
    facade = _FakeEvm();
    evm = facade;
  });

  tearDown(() => evm = realEvm);

  test("token maximum is the full balance without a fee update", () async {
    for (final currency in [CryptoCurrency.usdc, CryptoCurrency.usdcsol]) {
      final wallet = _FakeWallet();
      final balance = Money.parse("3.681039", currency);

      final amount = await pegarouteMaxAmount(wallet, balance, null);

      expect(amount, same(balance));
      expect(wallet.feesUpdated, isFalse);
    }
  });

  test("zero token balance is rejected", () async {
    await expectLater(
      pegarouteMaxAmount(_FakeWallet(), Money.zero(CryptoCurrency.usdc), null),
      throwsStateError,
    );
  });

  for (final currency in [
    CryptoCurrency.eth,
    CryptoCurrency.bnb,
    CryptoCurrency.baseEth,
    CryptoCurrency.arbEth,
    CryptoCurrency.maticpoly,
    CryptoCurrency.robEth,
  ]) {
    test("${currency.title}/${currency.tag} native maximum subtracts buffered fee x 1.2", () async {
      final wallet = _FakeWallet();
      final balance = Money.parse("1.001000000000000001", currency);

      final amount = await pegarouteMaxAmount(wallet, balance, _priority);

      expect(amount, Money.parse("0.999680000000000001", currency));
      expect(wallet.feesUpdated, isTrue);
      expect(wallet.priorities, [_priority.raw]);
    });
  }

  test("EVM native uses the 10,000 wei floor when it is higher than 10%", () async {
    facade.fee = "50000";
    final balance = Money.parse("1", CryptoCurrency.eth);

    final amount = await pegarouteMaxAmount(_FakeWallet(), balance, _priority);

    expect(amount, Money.parse("0.999999999999928", CryptoCurrency.eth));
  });

  for (final fee in [
    null,
    "",
    "0",
    "-1",
    "bad",
    "1000000000000000000",
    "2000000000000000000",
  ]) {
    test("EVM native rejects invalid or unaffordable fee $fee", () async {
      facade.fee = fee;
      await expectLater(
        pegarouteMaxAmount(
          _FakeWallet(),
          Money.parse("1", CryptoCurrency.eth),
          _priority,
        ),
        throwsStateError,
      );
    });
  }

  test("EVM native propagates a failed fee refresh and rejects a missing priority", () async {
    final balance = Money.parse("1", CryptoCurrency.eth);
    await expectLater(
      pegarouteMaxAmount(_FakeWallet(failFeeUpdate: true), balance, _priority),
      throwsStateError,
    );
    await expectLater(
      pegarouteMaxAmount(_FakeWallet(), balance, null),
      throwsStateError,
    );
  });

  for (final entry in [(CryptoCurrency.arbEth, 42161), (CryptoCurrency.robEth, 4663)]) {
    test("${entry.$1.tag} has no priority fee: a missing priority still reserves the fee", () async {
      final wallet = _FakeWallet(chainId: entry.$2);
      final balance = Money.parse("1.001000000000000001", entry.$1);

      final amount = await pegarouteMaxAmount(wallet, balance, null);

      expect(amount, Money.parse("0.999680000000000001", entry.$1));
      expect(wallet.priorities, [null]);
    });
  }

  for (final entry in [
    (CryptoCurrency.btc, WalletType.bitcoin),
    (CryptoCurrency.bch, WalletType.bitcoinCash),
    (CryptoCurrency.ltc, WalletType.litecoin),
    (CryptoCurrency.doge, WalletType.dogecoin),
  ]) {
    test("${entry.$1.title} maximum subtracts 20% of the send-all fee", () async {
      final wallet = _FakeUtxoWallet(type: entry.$2)
        ..estimate = Money.parse("0.9999", entry.$1);

      final amount = await pegarouteMaxAmount(
        wallet,
        Money.parse("1", entry.$1),
        _priority,
        customFeeRate: 7,
      );

      expect(amount, Money.parse("0.99988", entry.$1));
      expect(wallet.receivedPriority, _priority);
      expect(
        wallet.receivedCoinType,
        entry.$2 == WalletType.litecoin
            ? UnspentCoinType.nonMweb
            : UnspentCoinType.any,
      );
      expect(wallet.receivedCustomFeeRate, 7);
    });
  }

  test("UTXO maximum rejects zero, full-balance, >balance or wrong-asset estimates", () async {
    final wallet = _FakeUtxoWallet(type: WalletType.bitcoin);
    for (final amount in [
      Money.zero(CryptoCurrency.btc),
      Money.parse("1", CryptoCurrency.btc),
      Money.parse("2", CryptoCurrency.btc),
      Money.parse("0.9", CryptoCurrency.ltc),
    ]) {
      wallet.estimate = amount;
      await expectLater(
        pegarouteMaxAmount(wallet, Money.parse("1", CryptoCurrency.btc), _priority),
        throwsStateError,
      );
    }
  });

  test("Litecoin MWEB has no swap-all", () async {
    await expectLater(
      pegarouteMaxAmount(
        _FakeUtxoWallet(type: WalletType.litecoin),
        Money.parse("1", CryptoCurrency.ltcmweb),
        _priority,
      ),
      throwsStateError,
    );
  });

  test("XMR, SOL, TRX and ZEC native have no swap-all", () async {
    for (final currency in [
      CryptoCurrency.xmr,
      CryptoCurrency.sol,
      CryptoCurrency.trx,
      CryptoCurrency.zec,
    ]) {
      expect(pegarouteMaxFamily(currency), PegarouteMaxFamily.none);
      await expectLater(
        pegarouteMaxAmount(_FakeWallet(), Money.parse("1", currency), _priority),
        throwsStateError,
      );
    }
  });
}
