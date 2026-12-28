import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/electrum_transaction_history.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/electrum_transaction_resolver.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "raw_tx_hex.dart";

class _Unstubbed {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not stubbed in this fake");
}

class _FakeClient extends _Unstubbed implements ElectrumClient {
  @override
  bool isConnected = true;
}

class _FakeInfo extends _Unstubbed implements WalletInfo {
  @override
  WalletType type = WalletType.litecoin;
}

class _FakeHistory extends _Unstubbed implements ElectrumTransactionHistory {
  @override
  ObservableMap<String, ElectrumTransactionInfo> transactions = ObservableMap();

  int saveCalls = 0;

  @override
  void addOne(ElectrumTransactionInfo transaction) => transactions[transaction.id] = transaction;

  @override
  Future<void> save() async => saveCalls++;
}

class _FakeWallet extends _Unstubbed implements ElectrumWalletBase {
  _FakeWallet(this.hexByTxId, this.classificationAddressesSet);

  final Map<String, String> hexByTxId;
  final List<List<String>> fetches = [];
  void Function(List<String> txIds)? onFetch;

  @override
  Set<String> classificationAddressesSet;

  @override
  Map<int, Set<String>> get classificationAddressesSetByAccount => {0: classificationAddressesSet};

  @override
  final _FakeClient electrumClient = _FakeClient();

  @override
  final WalletInfo walletInfo = _FakeInfo();

  @override
  final BasedUtxoNetwork network = BitcoinNetwork.mainnet;

  @override
  final _FakeHistory transactionHistory = _FakeHistory();

  @override
  Future<bool> applyTransactionMetadata(
    ElectrumTransactionInfo info, {
    required String txId,
    String? txHex,
  }) async =>
      false;

  @override
  Future<Map<String, Map<String, dynamic>>> fetchTransactionVerboseBatch(
    List<String> txIds, {
    int timeoutMs = 0,
  }) async {
    fetches.add(txIds);
    onFetch?.call(txIds);
    return {
      for (final txId in txIds)
        if (hexByTxId[txId] case final String hex) txId: {"hex": hex},
    };
  }
}

void main() {
  final currency = walletTypeToCryptoCurrency(WalletType.litecoin);
  const network = BitcoinNetwork.mainnet;
  final ownKey = ECPrivate.random().getPublic();
  final changeKey = ECPrivate.random().getPublic();
  final strangerKey = ECPrivate.random().getPublic();
  final ownAddress = ownKey.toP2wpkhAddress().toAddress(network);
  final changeAddress = changeKey.toP2wpkhAddress().toAddress(network);

  String scriptOf(ECPublic key) => key.toP2wpkhAddress().toScriptPubKey().toHex();

  /// A send of 600,000: 100,000 to a stranger, 499,000 change, 1,000 fee.
  ({String parentId, String txId, Map<String, String> hexes}) send(int seed) {
    final parentHex = rawTxHex(
      inputs: [RawInput(txid: seed.toRadixString(16).padLeft(64, "0"))],
      outputs: [RawOutput(amount: 600000, scriptPubKey: scriptOf(ownKey))],
    );
    final parentId = BtcTransaction.fromRaw(parentHex).txId();
    final hex = rawTxHex(
      inputs: [RawInput(txid: parentId)],
      outputs: [
        RawOutput(amount: 100000, scriptPubKey: scriptOf(strangerKey)),
        RawOutput(amount: 499000, scriptPubKey: scriptOf(changeKey)),
      ],
    );
    final txId = BtcTransaction.fromRaw(hex).txId();
    return (parentId: parentId, txId: txId, hexes: {parentId: parentHex, txId: hex});
  }

  ElectrumTransactionInfo unresolved(String txId, {bool inputsResolved = false}) =>
      ElectrumTransactionInfo(
        WalletType.litecoin,
        id: txId,
        amount: Money.zero(currency),
        direction: TransactionDirection.outgoing,
        isPending: false,
        date: DateTime(2024),
        confirmations: 0,
        inputsOwnershipFullyResolved: inputsResolved,
      );

  Future<void> waitUntil(bool Function() condition) async {
    for (var i = 0; i < 300 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(condition(), isTrue);
  }

  test("uses addresses found and a confirmation seen while resolving", () async {
    final tx = send(1);
    final wallet = _FakeWallet(tx.hexes, {ownAddress});
    wallet.transactionHistory.addOne(unresolved(tx.txId));
    wallet.onFetch = (txIds) {
      if (txIds.contains(tx.parentId)) {
        wallet.classificationAddressesSet = {ownAddress, changeAddress};
        wallet.transactionHistory.transactions[tx.txId]!
          ..height = 800000
          ..confirmations = 2;
      }
    };

    ElectrumTransactionResolver(wallet).resolvePending();
    await waitUntil(() => wallet.transactionHistory.transactions[tx.txId]!.fee != null);

    final resolved = wallet.transactionHistory.transactions[tx.txId]!;
    expect(resolved.amount, Money.fromInt(100000, currency));
    expect(resolved.fee, Money.fromInt(1000, currency));
    expect(resolved.height, 800000);
    expect(resolved.confirmations, 2);
  });

  for (final removedOnFetch in [1, 2]) {
    test("doesn't bring back a transaction removed during parent fetch $removedOnFetch", () async {
      final tx = send(1);
      final parentHex = tx.hexes.remove(tx.parentId)!;
      final wallet = _FakeWallet(tx.hexes, {ownAddress, changeAddress});
      wallet.transactionHistory.addOne(unresolved(tx.txId));
      var parentFetches = 0;
      wallet.onFetch = (txIds) {
        if (txIds.contains(tx.parentId) && ++parentFetches == removedOnFetch) {
          wallet.hexByTxId[tx.parentId] = parentHex;
          wallet.transactionHistory.transactions.remove(tx.txId);
        }
      };

      ElectrumTransactionResolver(wallet).resolvePending();
      await waitUntil(() => parentFetches == removedOnFetch);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(wallet.transactionHistory.transactions, isEmpty);
      expect(wallet.transactionHistory.saveCalls, 0);
    });
  }

  test("a late first-pass fetch doesn't undo a resolved transaction", () async {
    final tx = send(1);
    final wallet = _FakeWallet(tx.hexes, {ownAddress, changeAddress});
    wallet.transactionHistory.addOne(unresolved(tx.txId)..isPending = true);
    final resolver = ElectrumTransactionResolver(wallet)..resolvePending();
    await waitUntil(() => wallet.transactionHistory.transactions[tx.txId]!.fee != null);
    final resolved = wallet.transactionHistory.transactions[tx.txId]!;

    final stored = resolver.storeFetched(
      unresolved(tx.txId)
        ..accountIndex = 1
        ..height = 800000
        ..confirmations = 2,
    );

    expect(stored, same(resolved));
    expect(wallet.transactionHistory.transactions[tx.txId], same(resolved));
    expect(stored.fee, Money.fromInt(1000, currency));
    expect(stored.amount, Money.fromInt(100000, currency));
    expect(stored.needsResolution, isFalse);
    expect(stored.accountIndex, 1);
    expect(stored.height, 800000);
    expect(stored.confirmations, 2);
    expect(stored.isPending, isFalse);
  });

  test("a first-pass fetch that got further replaces the stored transaction", () {
    final wallet = _FakeWallet({}, {ownAddress});
    wallet.transactionHistory.addOne(unresolved("tx")..to = "recipient");
    final fetched = unresolved("tx", inputsResolved: true)
      ..amount = Money.fromInt(5000, currency)
      ..fee = Money.fromInt(10, currency);

    final stored = ElectrumTransactionResolver(wallet).storeFetched(fetched);

    expect(stored, same(fetched));
    expect(wallet.transactionHistory.transactions["tx"], same(fetched));
    expect(stored.to, "recipient");
  });

  test("a first-pass fetch never overwrites a silent payment, only its account", () {
    final wallet = _FakeWallet({}, {ownAddress});
    final silentPayment = unresolved("tx", inputsResolved: true)
      ..amount = Money.fromInt(5000, currency)
      ..isReceivedSilentPayment = true;
    wallet.transactionHistory.addOne(silentPayment);

    final stored = ElectrumTransactionResolver(wallet).storeFetched(
      unresolved("tx", inputsResolved: true)
        ..fee = Money.fromInt(10, currency)
        ..accountIndex = 1,
    );

    expect(stored, same(silentPayment));
    expect(stored.amount, Money.fromInt(5000, currency));
    expect(stored.accountIndex, 1);
  });

  test("small transactions share round trips", () async {
    final txs = [for (var i = 1; i <= 8; i++) send(i)];
    final wallet = _FakeWallet({for (final tx in txs) ...tx.hexes}, {ownAddress, changeAddress});
    for (final tx in txs) {
      wallet.transactionHistory.addOne(unresolved(tx.txId));
    }

    ElectrumTransactionResolver(wallet).resolvePending();
    await waitUntil(
      () => wallet.transactionHistory.transactions.values.every((tx) => tx.fee != null),
    );

    expect(wallet.fetches.length, 2);
  });

  test("doesn't spend attempts while disconnected, and closing the view drops the tx", () async {
    final tx = send(1);
    final wallet = _FakeWallet(tx.hexes, {ownAddress});
    wallet.electrumClient.isConnected = false;
    wallet.transactionHistory.addOne(unresolved(tx.txId));
    final resolver = ElectrumTransactionResolver(wallet)..prioritize(tx.txId);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(wallet.fetches, isEmpty);
    expect(resolver.resolutionProgress[tx.txId]!.hasFailed, isFalse);

    resolver.stopPrioritizing(tx.txId);
    expect(resolver.resolutionProgress, isEmpty);
    resolver.stop();
  });

  test("an MWEB send record is never rebuilt", () {
    final mwebSend = ElectrumTransactionInfo(
      WalletType.litecoin,
      id: "digest",
      amount: Money.fromInt(1000, currency),
      fee: Money.zero(currency),
      direction: TransactionDirection.outgoing,
      isPending: false,
      date: DateTime(2024),
      confirmations: 1,
      inputAddresses: ["ltcmweb1qq"],
      outputAddresses: [],
    );

    expect(ElectrumTransactionResolver.isRebuildable(mwebSend), isFalse);
  });

  test("another account's side of a transfer doesn't flag it, a new own address does", () {
    final transfer = unresolved("transfer", inputsResolved: true)
      ..accountIndex = 0
      ..outputAddresses = ["other"]
      ..additionalInfo = {
        "ownedInputs": [
          {"address": ownAddress},
        ],
      };

    bool isStale(String address, int account) => ElectrumTransactionResolver.isStaleForAddress(
          transfer,
          address,
          addressAccountIndex: account,
        );
    expect(isStale("other", 1), isFalse);
    expect(isStale("other", 0), isTrue);
  });
}
