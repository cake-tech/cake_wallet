import 'package:cw_monero/api/account_list.dart';
import 'package:cw_monero/api/transaction_history.dart';
import 'package:cw_monero/api/wallet.dart';
import 'package:cw_monero/api/wallet_manager.dart';
import 'package:monero/monero.dart';
import 'package:monero/src/wallet2.dart';

Map<int, int> _subaddressAccountIndexes = {};

String getRawLabel(Wallet2Wallet w, {required int accountIndex, required int addressIndex}) {
  return ensureOpen(w).getSubaddressLabel(
          accountIndex: accountIndex, addressIndex: addressIndex) ??
      "";
}

void refreshSubaddresses(Wallet2Wallet w, {required int accountIndex}) =>
    _subaddressAccountIndexes[w.ffiAddress()] = accountIndex;

void forgetSubaddresses(int address) {
  _subaddressAccountIndexes.remove(address);
  _ttTxCounts.remove(address);
  _ttDetails.remove(address);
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
        ensureOpen(_w).getSubaddressLabel(accountIndex: accountIndex, addressIndex: addressIndex);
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

Map<int, int> _ttTxCounts = {};
Map<int, List<TinyTransactionDetails>> _ttDetails = {};

Future<List<Subaddress>> getAllSubaddresses(Wallet2Wallet w) async {
  if (isWalletClosed(w)) return [];
  final mutex = txHistoryMutex(w.ffiAddress());
  await mutex.acquire();
  try {
    if (isWalletClosed(w)) return [];
    txHistories[w.ffiAddress()] = w.history();
    final txCount = txHistories[w.ffiAddress()]!.count();
    if (_ttTxCounts[w.ffiAddress()] != txCount) {
      final List<TinyTransactionDetails> newttDetails = [];
      _ttTxCounts[w.ffiAddress()] = txCount;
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
      _ttDetails[w.ffiAddress()] = newttDetails;
    }
  } finally {
    mutex.release();
  }
  if (isWalletClosed(w)) return [];
  final accountIndex = _subaddressAccountIndexes[w.ffiAddress()] ?? 0;
  final size = w.numSubaddresses(accountIndex: accountIndex);
  final list = List.generate(size, (index) {
    final ttDetailsLocal = (_ttDetails[w.ffiAddress()] ?? []).where((element) {
      final address = getAddress(w,
        accountIndex: accountIndex,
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
      accountIndex: accountIndex,
      addressIndex: index,
      received: received,
      txCount: ttDetailsLocal.length,
    );
  }).reversed.toList();
  if (list.length == 0) {
    list.add(Subaddress(w,
      addressIndex: accountIndex,
      accountIndex: 0,
      received: 0,
      txCount: 0,
    ));
  }
  return list;
}

int numSubaddresses(Wallet2Wallet w, int subaccountIndex) {
  return ensureOpen(w).numSubaddresses(accountIndex: subaccountIndex) ?? 0;
}

Future<void> addSubaddress(Wallet2Wallet w, {required int accountIndex, required String label}) async {
  ensureOpen(w).addSubaddress(accountIndex: accountIndex, label: label);
  refreshSubaddresses(w, accountIndex: accountIndex);
  await store(w);
}

Future<void> setLabelForSubaddress(Wallet2Wallet w,
    {required int accountIndex, required int addressIndex, required String label}) async {
  ensureOpen(w).setSubaddressLabel(
      accountIndex: accountIndex, addressIndex: addressIndex, label: label);
  await store(w);
}
