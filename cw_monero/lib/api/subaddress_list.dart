import 'package:cw_monero/api/account_list.dart';
import 'package:cw_monero/api/transaction_history.dart';
import 'package:cw_monero/api/wallet.dart';
import 'package:monero/monero.dart';
import 'package:monero/src/wallet2.dart';
import "package:mutex/mutex.dart";

bool isUpdating = false;

class SubaddressInfoMetadata {
  SubaddressInfoMetadata({
    required this.accountIndex,
  });
  int accountIndex;
}

SubaddressInfoMetadata? subaddress = null;

String getRawLabel(Wallet2Wallet w, {required int accountIndex, required int addressIndex}) {
  return w.getSubaddressLabel(
          accountIndex: accountIndex, addressIndex: addressIndex) ??
      "";
}

void refreshSubaddresses({required int accountIndex}) {
  try {
    isUpdating = true;
    subaddress = SubaddressInfoMetadata(accountIndex: accountIndex);
    isUpdating = false;
  } catch (e) {
    isUpdating = false;
    rethrow;
  }
}

class Subaddress {
  Subaddress(this._w, {
    required this.addressIndex,
    required this.accountIndex,
    required this.received,
    required this.txCount,
  });

  final Wallet2Wallet _w;

  late String address = getAddress(
    _w,
    accountIndex: accountIndex,
    addressIndex: addressIndex,
  );
  final int addressIndex;
  final int accountIndex;
  final int received;
  final int txCount;
  String get label {
    final localLabel =
        _w.getSubaddressLabel(accountIndex: accountIndex, addressIndex: addressIndex);
    if (localLabel.startsWith("#$addressIndex"))
      return localLabel; // don't duplicate the ID if it was user-providen
    return "#$addressIndex ${localLabel}".trim();
  }
}

class TinyTransactionDetails {
  TinyTransactionDetails({
    required this.address,
    required this.amount,
  });
  final List<String> address;
  final int amount;
}

int lastWptr = 0;
int lastTxCount = 0;
List<TinyTransactionDetails> ttDetails = [];

Future<List<Subaddress>> getAllSubaddresses(Wallet2Wallet w) async {
  try {
    await (txHistoryMutexes[w.ffiAddress()] ??= Mutex()).acquire();
    txHistories[w.ffiAddress()] = w.history();
    final txCount = txHistories[w.ffiAddress()]!.count();
    if (lastTxCount != txCount && lastWptr != w.ffiAddress()) {
      final List<TinyTransactionDetails> newttDetails = [];
      lastTxCount = txCount;
      lastWptr = w.ffiAddress();
      for (var i = 0; i < txCount; i++) {
        final tx = txHistories[w.ffiAddress()]!.transaction(i);
        if (tx.direction() == TransactionInfo_Direction.Out.index) continue;
        final subaddrs = tx.subaddrIndex().split(",");
        final account = tx.subaddrAccount();
        newttDetails.add(TinyTransactionDetails(
          address: List.generate(
              subaddrs.length,
              (index) => getAddress(w,
                  accountIndex: account, addressIndex: int.tryParse(subaddrs[index]) ?? 0)),
          amount: tx.amount(),
        ));
      }
      ttDetails.clear();
      ttDetails.addAll(newttDetails);
    }
  } finally {
    (txHistoryMutexes[w.ffiAddress()] ??= Mutex()).release();
  }
  final size = w.numSubaddresses(accountIndex: subaddress!.accountIndex);
  final list = List.generate(size, (index) {
    final ttDetailsLocal = ttDetails.where((element) {
      final address = getAddress(w,
        accountIndex: subaddress!.accountIndex,
        addressIndex: index,
      );
      if (element.address.contains(address)) return true;
      return false;
    }).toList();
    int received = 0;
    for (var i = 0; i < ttDetailsLocal.length; i++) {
      received += ttDetailsLocal[i].amount;
    }
    return Subaddress(w,
      accountIndex: subaddress!.accountIndex,
      addressIndex: index,
      received: received,
      txCount: ttDetailsLocal.length,
    );
  }).reversed.toList();
  if (list.length == 0) {
    list.add(Subaddress(w,
      addressIndex: subaddress!.accountIndex,
      accountIndex: 0,
      received: 0,
      txCount: 0,
    ));
  }
  return list;
}

int numSubaddresses(Wallet2Wallet w, int subaccountIndex) {
  return w.numSubaddresses(accountIndex: subaccountIndex) ?? 0;
}

Future<void> addSubaddress(Wallet2Wallet w, {required int accountIndex, required String label}) async {
  w.addSubaddress(accountIndex: accountIndex, label: label);
  refreshSubaddresses(accountIndex: accountIndex);
  await store(w);
}

Future<void> setLabelForSubaddress(Wallet2Wallet w,
    {required int accountIndex, required int addressIndex, required String label}) async {
  w.setSubaddressLabel(
      accountIndex: accountIndex, addressIndex: addressIndex, label: label);
  await store(w);
}
