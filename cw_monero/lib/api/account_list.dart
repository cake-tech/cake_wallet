import 'dart:async';

import 'package:cw_monero/api/wallet.dart';
import 'package:cw_monero/api/wallet_manager.dart';
import 'package:cw_monero/monero_account_list.dart';
import 'package:monero/src/wallet2.dart';

bool isViewOnly(Wallet2Wallet w) => int.tryParse(ensureOpen(w).secretSpendKey()) == 0;

Map<int, Wallet2WalletListener> _wlptrs = {};


void releaseWalletListener(int address) {
  _wlptrs.remove(address);
}

Wallet2WalletListener? getWlptr(Wallet2Wallet w) {
  if (isWalletClosed(w)) {
    return null;
  }
  if (_wlptrs[w.ffiAddress()] == null) {
    _wlptrs[w.ffiAddress()] = w.getWalletListener();
  }

  return _wlptrs[w.ffiAddress()];
}

Wallet2SubaddressAccount refreshAccounts(Wallet2Wallet w) => ensureOpen(w).subaddressAccount()..refresh();

List<Wallet2SubaddressAccountRow> getAllAccount(Wallet2Wallet w) {
  // final size = monero.Wallet_numSubaddressAccounts(wptr!);
  final subaddressAccount = refreshAccounts(w);
  int size = subaddressAccount.getAll_size();
  if (size == 0) {
    w.addSubaddressAccount();
    w.status();
    return [];
  }
  return List.generate(size, subaddressAccount.getAll_byIndex);
}

void addAccount(Wallet2Wallet w, {required String label}) {
  ensureOpen(w).addSubaddressAccount(label: label);
  unawaited(store(w));
}

void setLabelForAccount(Wallet2Wallet w, {required int accountIndex, required String label}) {
  ensureOpen(w).subaddressAccount().setLabel(accountIndex: accountIndex, label: label);
  MoneroAccountListBase.cachedAccounts[w.ffiAddress()] = [];
  refreshAccounts(w);
  unawaited(store(w));
}
