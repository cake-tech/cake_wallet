import 'package:cw_core/subaddress.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_wownero/api/coins_info.dart';
import 'package:cw_wownero/api/subaddress_list.dart' as subaddress_list;
import 'package:cw_wownero/api/wallet.dart';
import 'package:flutter/services.dart';
import 'package:mobx/mobx.dart';

part 'wownero_subaddress_list.g.dart';

class WowneroSubaddressList = WowneroSubaddressListBase with _$WowneroSubaddressList;

abstract class WowneroSubaddressListBase with Store {
  WowneroSubaddressListBase()
      : _isRefreshing = false,
        _isUpdating = false,
        subaddresses = ObservableList<Subaddress>();

  final List<String> _usedAddresses = [];

  @observable
  ObservableList<Subaddress> subaddresses;

  bool _isRefreshing;
  bool _isUpdating;

  void update({required int accountIndex}) {
    refreshCoins(accountIndex);

    if (_isUpdating) {
      return;
    }

    try {
      _isUpdating = true;
      refresh(accountIndex: accountIndex);
      subaddresses.clear();
      subaddresses.addAll(getAll());
      _isUpdating = false;
    } catch (e) {
      _isUpdating = false;
      rethrow;
    }
  }

  List<Subaddress> getAll() {
    var subaddresses = subaddress_list.getAllSubaddresses();

    if (subaddresses.length > 2) {
      final primary = subaddresses.first;
      final rest = subaddresses.sublist(1).reversed;
      subaddresses = [primary] + rest.toList();
    }

    return subaddresses.map((s) {
      final address = s.address;
      final label = s.label;
      final id = s.addressIndex;
      final hasDefaultAddressName = label.toLowerCase() == 'Primary account'.toLowerCase() ||
          label.toLowerCase() == 'Untitled account'.toLowerCase();
      final isPrimaryAddress = id == 0 && hasDefaultAddressName;
      return Subaddress(
          id: id,
          address: address,
          balance: (s.received / 1e12).toStringAsFixed(6),
          txCount: s.txCount,
          label: isPrimaryAddress
              ? 'Primary address'
              : hasDefaultAddressName
                  ? ''
                  : label);
    }).toList();
  }

  Future<void> addSubaddress({required int accountIndex, required String label}) async {
    await subaddress_list.addSubaddress(accountIndex: accountIndex, label: label);
    update(accountIndex: accountIndex);
  }

  Future<void> setLabelSubaddress(
      {required int accountIndex, required int addressIndex, required String label}) async {
    await subaddress_list.setLabelForSubaddress(
        accountIndex: accountIndex, addressIndex: addressIndex, label: label);
    update(accountIndex: accountIndex);
  }

  void refresh({required int accountIndex}) {
    if (_isRefreshing) {
      return;
    }

    try {
      _isRefreshing = true;
      subaddress_list.refreshSubaddresses(accountIndex: accountIndex);
      _isRefreshing = false;
    } on PlatformException catch (e) {
      _isRefreshing = false;
      printV(e);
      rethrow;
    }
  }

  Future<void> updateWithAutoGenerate({
    required int accountIndex,
    required String defaultLabel,
    required List<String> usedAddresses,
  }) async {
    // Guard first: a concurrent caller must not merge used addresses into a
    // run it will not wait for, and must keep reading the previous list.
    if (_isUpdating) {
      return;
    }
    _usedAddresses.addAll(usedAddresses);
    final _all = _usedAddresses.toSet().toList();
    _usedAddresses.clear();
    _usedAddresses.addAll(_all);

    try {
      _isUpdating = true;
      refresh(accountIndex: accountIndex);
      final newSubAddresses =
          await _getAllUnusedAddresses(accountIndex: accountIndex, label: defaultLabel);
      // Replace only once the new list is ready, never clear before the await.
      subaddresses.clear();
      subaddresses.addAll(newSubAddresses);
    } catch (e) {
      rethrow;
    } finally {
      _isUpdating = false;
    }
  }

  Future<List<Subaddress>> _getAllUnusedAddresses(
      {required int accountIndex, required String label}) async {
    var allAddresses = subaddress_list.getAllSubaddresses();
    // Addresses come in reversed order, so first is the latest one.
    // Keep generating while there is only the primary address (autorotate
    // must not present it as the receive address) or the latest address is
    // already used. The progress guard stops the loop if the native side
    // does not actually add a subaddress, instead of recursing forever or
    // throwing into save().
    while (allAddresses.length <= 1 || _usedAddresses.contains(allAddresses.first.address)) {
      final before = allAddresses.length;
      await subaddress_list.addSubaddress(accountIndex: accountIndex, label: label);
      allAddresses = subaddress_list.getAllSubaddresses();
      if (allAddresses.length <= before) {
        printV('addSubaddress made no progress, stopping autorotate');
        break;
      }
    }

    // Ascending order, like Monero: first is the primary address and last is
    // the receive address. Returning the native descending order made .last
    // the primary address, so autorotate never moved off it.
    return allAddresses.map((s) {
      final id = s.addressIndex;
      final address = s.address;
      final label = s.label;
      return Subaddress(
          id: id,
          address: address,
          balance: (s.received / 1e12).toStringAsFixed(6),
          txCount: s.txCount,
          label: id == 0 && label.toLowerCase() == 'Primary account'.toLowerCase()
              ? 'Primary address'
              : label);
    }).toList().reversed.toList();
  }
}
