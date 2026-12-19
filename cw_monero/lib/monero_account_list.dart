import 'package:cw_core/monero_amount_format.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_monero/api/wallet_manager.dart';
import 'package:mobx/mobx.dart';
import 'package:monero/src/wallet2.dart';
import 'package:cw_core/account.dart';
import 'package:cw_monero/api/account_list.dart' as account_list;
import 'package:monero/src/monero.dart';

part 'monero_account_list.g.dart';

class MoneroAccountList = MoneroAccountListBase with _$MoneroAccountList;

abstract class MoneroAccountListBase with Store {
  MoneroAccountListBase(this._w)
      : accounts = ObservableList<Account>(),
        _isRefreshing = false,
        _isUpdating = false {
    refresh();
  }

  final Wallet2Wallet _w;

  @observable
  ObservableList<Account> accounts;
  bool _isRefreshing;
  bool _isUpdating;

  void update() async {
    if (_isUpdating) {
      return;
    }

    try {
      _isUpdating = true;
      refresh();
      final accounts = getAll();

      if (accounts.isNotEmpty) {
        this.accounts.clear();
        this.accounts.addAll(accounts);
      }

      _isUpdating = false;
    } catch (e) {
      _isUpdating = false;
      rethrow;
    }
  }

  static Map<int, List<Account>> cachedAccounts = {};

  List<Account> getAll() {
    final allAccounts = account_list.getAllAccount(_w);
    final currentCount = allAccounts.length;
    cachedAccounts[_w.ffiAddress()] ??= [];

    if (cachedAccounts[_w.ffiAddress()]!.length == currentCount) {
      return cachedAccounts[_w.ffiAddress()]!;
    }

    cachedAccounts[_w.ffiAddress()] = allAccounts.map((accountRow) {
      final balance = accountRow.getUnlockedBalance();

      return Account(
        id: accountRow.getRowId(),
        label: accountRow.getLabel(),
        balance:
            moneroAmountToString(amount: _w.amountFromString(balance)),
      );
    }).toList();

    return cachedAccounts[_w.ffiAddress()]!;
  }

  void addAccount({required String label}) {
    account_list.addAccount(_w, label: label);
    update();
  }

  void setLabelAccount({required int accountIndex, required String label}) {
    account_list.setLabelForAccount(_w, accountIndex: accountIndex, label: label);
    cachedAccounts.remove(_w.ffiAddress());
    update();
  }

  void refresh() {
    if (_isRefreshing) {
      return;
    }

    try {
      _isRefreshing = true;
      account_list.refreshAccounts(_w);
      _isRefreshing = false;
    } catch (e) {
      _isRefreshing = false;
      printV(e);
      rethrow;
    }
  }
}
