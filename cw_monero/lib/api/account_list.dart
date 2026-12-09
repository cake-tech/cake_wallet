import 'dart:async';

import 'package:cw_monero/api/wallet.dart';
import 'package:cw_monero/monero_account_list.dart';
import 'package:monero/src/wallet2.dart';

bool isViewOnly(Wallet2Wallet w) => int.tryParse(w.secretSpendKey()) == 0;

Map<int, Wallet2WalletListener> _wlptrs = {};


void releaseWalletListener(int address) {
  _wlptrs.remove(address);
}

Wallet2WalletListener? getWlptr(Wallet2Wallet w) {
  if (_wlptrs[w.ffiAddress()] == null) {
    _wlptrs[w.ffiAddress()] = w.getWalletListener();
  }

  return _wlptrs[w.ffiAddress()];
}

Wallet2SubaddressAccount? subaddressAccount;

bool isUpdating = false;

void refreshAccounts(Wallet2Wallet w) {
  try {
    isUpdating = true;
    subaddressAccount = w.subaddressAccount();
    subaddressAccount?.refresh();
    isUpdating = false;
  } catch (e) {
    isUpdating = false;
    rethrow;
  }
}

List<Wallet2SubaddressAccountRow> getAllAccount(Wallet2Wallet w) {
  // final size = monero.Wallet_numSubaddressAccounts(wptr!);
  refreshAccounts(w);
  int size = subaddressAccount!.getAll_size();
  if (size == 0) {
    w.addSubaddressAccount();
    w.status();
    return [];
  }
  return List.generate(size, (index) {
    return subaddressAccount!.getAll_byIndex(index);
  });
}

void addAccount(Wallet2Wallet w, {required String label}) {
  w.addSubaddressAccount(label: label);
  unawaited(store(w));
}

void setLabelForAccount(Wallet2Wallet w, {required int accountIndex, required String label}) {
  subaddressAccount!.setLabel(accountIndex: accountIndex, label: label);
  MoneroAccountListBase.cachedAccounts[w.ffiAddress()] = [];
  refreshAccounts(w);
  unawaited(store(w));
}
