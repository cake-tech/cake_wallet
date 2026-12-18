import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_monero/api/account_list.dart';
import 'package:cw_monero/api/exceptions/creation_transaction_exception.dart';
import 'package:cw_monero/api/monero_output.dart';
import 'package:cw_monero/api/structs/pending_transaction.dart';
import 'package:cw_monero/api/wallet.dart';
import "package:cw_monero/api/wallet_manager.dart";
import 'package:cw_monero/exceptions/monero_transaction_creation_exception.dart';
import 'package:ffi/ffi.dart';
import 'package:monero/src/monero.dart';
import 'package:monero/monero.dart' as monero;
import 'package:monero/src/wallet2.dart';
import 'package:monero/src/generated_bindings_monero.g.dart' as monero_gen;
import 'package:mutex/mutex.dart';

String _formatTransactionError(String error) {
  final message = error.replaceAll(
    RegExp(
      r'(?:[A-Za-z]:)?[\\/][^\s:]*\.(?:c|cc|cpp|cxx|h|hpp|hxx):\d+:(?:[A-Za-z0-9_]+:)?\s*',
    ),
    '',
  );
  if (message.contains("RPC error")) {
    return "Invalid node response, please try again or switch node\n\ntrace: $message";
  }
  return message;
}

Map<int, Map<String, String>> txKeys = {};
String getTxKey(Wallet2Wallet w, String txId) {
  ensureOpen(w);
  txKeys[w.ffiAddress()] ??= {};
  if (txKeys[w.ffiAddress()]![txId] != null) {
    return txKeys[w.ffiAddress()]![txId]!;
  }
  final txKey = w.getTxKey(txid: txId);
  final status = w.status();
  if (status != 0) {
    w.errorString();
    txKeys[w.ffiAddress()]![txId] = "";
    return "";
  }
  txKeys[w.ffiAddress()]![txId] = txKey;
  return txKey;
}

// final txHistoryMutex = Mutex();
// Wallet2TransactionHistory? txhistory;

Map<int, Mutex> txHistoryMutexes = {};
Map<int, Wallet2TransactionHistory> txHistories = {};

Mutex txHistoryMutex(int address) => txHistoryMutexes[address] ??= Mutex();

void forgetTransactions(int address) {
  txKeys.remove(address);
  txCache.remove(address);
  txHistories.remove(address);
  txHistoryMutexes.remove(address);
  _refreshingTx.remove(address);
}

Set<int> _refreshingTx = {};
Future<void> refreshTransactions(Wallet2Wallet w) async {
  if (isWalletClosed(w)) return;
  if (!_refreshingTx.add(w.ffiAddress())) return;
  final mutex = txHistoryMutex(w.ffiAddress());
  await mutex.acquire();
  try {
    if (isWalletClosed(w)) return;
    final ptr = (txHistories[w.ffiAddress()] ??= w.history()).ffiAddress();
    await Isolate.run(() {
      monero.TransactionHistory_refresh(Pointer.fromAddress(ptr));
    });
    await Future.delayed(Duration.zero);
  } finally {
    mutex.release();
    _refreshingTx.remove(w.ffiAddress());
  }
}

int countOfTransactions(Wallet2Wallet w) => txHistories[ensureOpen(w).ffiAddress()]!.count();

Future<List<Transaction>> getAllTransactions(Wallet2Wallet w) async {
  List<Transaction> dummyTxs = [];

  if (isWalletClosed(w)) return [];
  final mutex = txHistoryMutex(w.ffiAddress());
  await mutex.acquire();
  if (isWalletClosed(w)) {
    mutex.release();
    return [];
  }
  final list = <Transaction>[];
  try {
    txHistories[w.ffiAddress()] ??= w.history();
    final startAddress = txHistories[w.ffiAddress()]!.ffiAddress() * w.ffiAddress();
    int size = countOfTransactions(w);
    for (int index = 0; index < size; index++) {
      if (index % 25 == 0) {
        // Give main thread a chance to do other things.
        await Future.delayed(Duration.zero);
        if (isWalletClosed(w)) break;
      }
      if (txHistories[w.ffiAddress()]!.ffiAddress() * w.ffiAddress() != startAddress) {
        printV("Loop broken because txhistory!.address * wptr!.address != startAddress");
        break;
      }
      final txInfo = txHistories[w.ffiAddress()]!.transaction(index);
      final txHash = txInfo.hash();
      txCache[w.ffiAddress()] ??= {};
      txCache[w.ffiAddress()]![txHash] = Transaction(w, txInfo: txInfo);
      list.add(txCache[w.ffiAddress()]![txHash]!);
    }
  } finally {
    mutex.release();
  }
  if (isWalletClosed(w)) return [];
  final accts = w.numSubaddressAccounts();
  for (var i = 0; i < accts; i++) {
    final fullBalance = w.balance(accountIndex: i);
    final availBalance = w.unlockedBalance(accountIndex: i);
    if (fullBalance > availBalance) {
      if (list
          .where((element) => element.accountIndex == i && element.isConfirmed == false)
          .isEmpty) {
        dummyTxs.add(Transaction.dummy(
          w,
          displayLabel: "",
          description: "",
          fee: 0,
          confirmations: 0,
          blockheight: 0,
          accountIndex: i,
          addressIndex: 0,
          addressIndexList: [0],
          paymentId: "",
          amount: fullBalance - availBalance,
          isSpend: false,
          hash: "pending",
          key: "",
          txInfo: DummyTransaction(),
        )..timeStamp = DateTime.now());
      }
    }
  }
  list.addAll(dummyTxs);
  return list;
}

class DummyTransaction implements Wallet2TransactionInfo {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<int, Map<String, Transaction>> txCache = {};
Future<Transaction> getTransaction(Wallet2Wallet w, String txId) async {
  ensureOpen(w);
  if (txCache[w.ffiAddress()] != null &&
      txCache[w.ffiAddress()]![txId] != null) {
    return txCache[w.ffiAddress()]![txId]!;
  }
  final mutex = txHistoryMutex(w.ffiAddress());
  await mutex.acquire();
  try {
    ensureOpen(w);
    final tx = (txHistories[w.ffiAddress()] ??= w.history()).transactionById(txId);
    final txDart = Transaction(w, txInfo: tx);
    txCache[w.ffiAddress()] ??= {};
    txCache[w.ffiAddress()]![txId] = txDart;
    return txDart;
  } finally {
    mutex.release();
  }
}

Future<PendingTransactionDescription> createTransactionSync(Wallet2Wallet w,
    {required String address,
    required String paymentId,
    required int priorityRaw,
    String? amount,
    int accountIndex = 0,
    List<String> preferredInputs = const []}) async {
  final amt = amount == null ? 0 : ensureOpen(w).amountFromString(amount);

  if (amount != null && amt == 0) {
    throw MoneroTransactionCreationException(
        'Refusing to create a transaction with a zero amount: 0 is the sweep-all ');
  }

  final waddr = w.ffiAddress();

  // force reconnection in case the os killed the connection?
  // fixes failed to get block height error.
  Isolate.run(() async {
    monero.Wallet_synchronized(Pointer.fromAddress(waddr));
  });

  final address_ = address.toNativeUtf8();
  final paymentId_ = paymentId.toNativeUtf8();
  if (preferredInputs.isEmpty) {
    throw MoneroTransactionCreationException(
        "No inputs provided, transaction cannot be constructed");
  }

  final preferredInputs_ = preferredInputs.join(monero.defaultSeparatorStr).toNativeUtf8();

  final addraddr = address_.address;
  final paymentIdAddr = paymentId_.address;
  final preferredInputsAddr = preferredInputs_.address;
  final spaddr = monero.defaultSeparator.address;
  final pendingTxPtr = Pointer<Void>.fromAddress(await Isolate.run(() {
    final tx =
        monero_gen.MoneroC(DynamicLibrary.open(monero.libPath)).MONERO_Wallet_createTransaction(
      Pointer.fromAddress(waddr),
      Pointer.fromAddress(addraddr).cast(),
      Pointer.fromAddress(paymentIdAddr).cast(),
      amt,
      1,
      priorityRaw,
      accountIndex,
      Pointer.fromAddress(preferredInputsAddr).cast(),
      Pointer.fromAddress(spaddr),
    );
    return tx.address;
  }));
  final Wallet2PendingTransaction pendingTx = MoneroPendingTransaction(pendingTxPtr);
  calloc.free(address_);
  calloc.free(paymentId_);
  calloc.free(preferredInputs_);
  final String? error = (() {
    final status = pendingTx.status();
    if (status == 0) {
      return null;
    }
    return pendingTx.errorString();
  })();

  if (error != null) {
    throw CreationTransactionException(message: _formatTransactionError(error));
  }

  final rAmt = pendingTx.amount();
  final rFee = pendingTx.fee();
  final rHash = pendingTx.txid('');
  final rHex = pendingTx.hex('');

  return PendingTransactionDescription(
    amount: rAmt,
    fee: rFee,
    hash: rHash,
    hex: rHex,
    txCount: pendingTx.txCount(),
    pointerAddress: pendingTx.ffiAddress(),
  );
}

Future<PendingTransactionDescription> createTransactionMultDest(Wallet2Wallet w,
    {required List<MoneroOutput> outputs,
    required String paymentId,
    required int priorityRaw,
    int accountIndex = 0,
    List<String> preferredInputs = const []}) async {
  ensureOpen(w);
  final dstAddrs = outputs.map((e) => e.address).toList();
  final amounts = outputs.map((e) => w.amountFromString(e.amount)).toList();

  final waddr = w.ffiAddress();

  // force reconnection in case the os killed the connection
  Isolate.run(() async {
    monero.Wallet_synchronized(Pointer.fromAddress(waddr));
  });

  final txptr = Pointer<Void>.fromAddress(await Isolate.run(() {
    return monero.Wallet_createTransactionMultDest(
      Pointer.fromAddress(waddr),
      dstAddr: dstAddrs,
      isSweepAll: false,
      amounts: amounts,
      mixinCount: 0,
      pendingTransactionPriority: priorityRaw,
      subaddr_account: accountIndex,
    ).address;
  }));

  final Wallet2PendingTransaction tx = MoneroPendingTransaction(txptr);

  if (tx.status() != 0) {
    throw CreationTransactionException(message: _formatTransactionError(tx.errorString()));
  }

  return PendingTransactionDescription(
    amount: tx.amount(),
    fee: tx.fee(),
    hash: tx.txid(''),
    hex: tx.hex(''),
    pointerAddress: tx.ffiAddress(),
    txCount: tx.txCount(),
  );
}

Future<String?> commitTransactionFromPointerAddress(Wallet2Wallet w, {required int address, required bool useUR}) =>
    commitTransaction(w, tx: MoneroPendingTransaction(Pointer.fromAddress(address)), useUR: useUR);

Future<String?> commitTransaction(Wallet2Wallet w,
    {required Wallet2PendingTransaction tx, required bool useUR}) async {
  ensureOpen(w);
  final txCommit = useUR
      ? tx.commitUR(120)
      : await Isolate.run(() {
          monero.PendingTransaction_commit(
            Pointer.fromAddress(tx.ffiAddress()),
            filename: '',
            overwrite: false,
          );
          return null;
        });

  String? error = (() {
    final status = tx.status();
    if (status == 0) {
      return null;
    }
    return tx.errorString();
  })();
  if (error == null && !isWalletClosed(w)) {
    error = (() {
      final status = w.status();
      if (status == 0) {
        return null;
      }
      return w.errorString();
    })();
  }
  if (error != null && error != "no tx keys found for this txid") {
    throw CreationTransactionException(message: _formatTransactionError(error));
  }
  unawaited(() async {
    storeSync(w, force: true);
    await Future.delayed(Duration(seconds: 5));
    storeSync(w, force: true);
  }());
  return Future.value(txCommit);
}

class Transaction {

  final Wallet2Wallet _w;
  final String displayLabel;
  late final String subaddressLabel = ensureOpen(_w).getSubaddressLabel(
    accountIndex: accountIndex,
    addressIndex: addressIndex,
  );
  late final String address = getAddress(_w,
    accountIndex: accountIndex,
    addressIndex: addressIndex,
  );
  late final List<String> addressList = List.generate(
      addressIndexList.length,
      (index) => getAddress(_w,
            accountIndex: accountIndex,
            addressIndex: addressIndexList[index],
          ));
  final String description;
  final int fee;
  final int confirmations;
  late final bool isPending = confirmations < 10;
  final int blockheight;
  final int addressIndex;
  final int accountIndex;
  final List<int> addressIndexList;
  final String paymentId;
  final int amount;
  final bool isSpend;
  late DateTime timeStamp;
  late final bool isConfirmed = !isPending;
  final String hash;
  final String key;

  Map<String, dynamic> toJson() {
    return {
      "displayLabel": displayLabel,
      "subaddressLabel": subaddressLabel,
      "address": address,
      "description": description,
      "fee": fee,
      "confirmations": confirmations,
      "isPending": isPending,
      "blockheight": blockheight,
      "accountIndex": accountIndex,
      "addressIndex": addressIndex,
      "paymentId": paymentId,
      "amount": amount,
      "isSpend": isSpend,
      "timeStamp": timeStamp.toIso8601String(),
      "isConfirmed": isConfirmed,
      "hash": hash,
    };
  }

  // final SubAddress? subAddress;
  // List<Transfer> transfers = [];
  // final int txIndex;
  final Wallet2TransactionInfo txInfo;
  Transaction(this._w, {
    required this.txInfo,
  })  : displayLabel = txInfo.label(),
        hash = txInfo.hash(),
        timeStamp = DateTime.fromMillisecondsSinceEpoch(
          txInfo.timestamp() * 1000,
        ),
        isSpend = txInfo.direction() == monero.TransactionInfo_Direction.Out.index,
        amount = txInfo.amount(),
        paymentId = txInfo.paymentId(),
        accountIndex = txInfo.subaddrAccount(),
        addressIndex = int.tryParse(txInfo.subaddrIndex().split(", ")[0]) ?? 0,
        addressIndexList =
            txInfo.subaddrIndex().split(", ").map((e) => int.tryParse(e) ?? 0).toList(),
        blockheight = txInfo.blockHeight(),
        confirmations = txInfo.confirmations(),
        fee = txInfo.fee(),
        description = txInfo.description(),
        key = getTxKey(_w, txInfo.hash());

  Transaction.dummy(
      this._w,
      {required this.displayLabel,
      required this.description,
      required this.fee,
      required this.confirmations,
      required this.blockheight,
      required this.accountIndex,
      required this.addressIndexList,
      required this.addressIndex,
      required this.paymentId,
      required this.amount,
      required this.isSpend,
      required this.hash,
      required this.key,
      required this.txInfo});
}
