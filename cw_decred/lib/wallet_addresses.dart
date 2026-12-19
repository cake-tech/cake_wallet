import 'dart:convert';
import "package:cw_core/address_entry.dart";
import 'package:cw_core/payment_uris.dart';
import 'package:cw_core/receive_page_option.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:mobx/mobx.dart';

import 'package:cw_core/wallet_addresses.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_decred/api/libdcrwallet.dart';
import "package:cw_decred/api/util.dart";

part 'wallet_addresses.g.dart';

class DecredWalletAddresses = DecredWalletAddressesBase with _$DecredWalletAddresses;

abstract class DecredWalletAddressesBase extends WalletAddresses with Store {
  DecredWalletAddressesBase(super.walletInfo, this._libwallet, super.isTestnet);

  final Libwallet _libwallet;
  String _currentAddr = '';

  @observable
  bool isEnabledAutoGenerateSubaddress = true;

  @observable
  String selectedAddr = '';

  @override
  @computed
  String get address => selectedAddr;

  @override
  set address(value) => selectedAddr = value;

  @override
  Future<void> init() async {
    addressesMap = await walletInfo.getAddresses();
    addressInfos = await walletInfo.getAddressInfos();
    usedAddresses = await walletInfo.getUsedAddresses();
    manualAddresses = await walletInfo.getManualAddresses();
    hiddenAddresses = await walletInfo.getHiddenAddresses();
    await updateAddressesInBox();
  }

  @override
  Future<void> updateAddressesInBox() async {
    final addrs = await _libAddresses();
    final allAddrs = List<String>.from(addrs.usedAddrs)..addAll(addrs.unusedAddrs);

    // Add all addresses.
    allAddrs.forEach((addr) {
      if (addressesMap.containsKey(addr)) return;

      addressesMap[addr] = "";
      addressInfos[0] ??= [];
      addressInfos[0]?.add(
        WalletInfoAddressInfo(
          walletInfoId: walletInfo.internalId,
          mapKey: 0,
          address: addr,
          label: "",
          accountIndex: 0,
        ),
      );
    });

    // Add used addresses.
    addrs.usedAddrs.forEach((addr) {
      if (!usedAddresses.contains(addr)) usedAddresses.add(addr);
    });

    if (addrs.unusedAddrs.length > 0 && addrs.unusedAddrs[0] != _currentAddr) {
      _currentAddr = addrs.unusedAddrs[0];
      selectedAddr = _currentAddr;
    }

    await saveAddressesInBox();
  }

  List<WalletInfoAddressInfo> getAddressInfos() {
    if (addressInfos.containsKey(0)) return addressInfos[0]!;

    return <WalletInfoAddressInfo>[];
  }

  Future<void> updateAddress(String address, String label) async {
    if (!addressInfos.containsKey(0)) return;

    addressInfos[0]!.forEach((info) {
      if (info.address == address) info.label = label;
    });
    await saveAddressesInBox();
  }

  Future<_LibAddresses> _libAddresses() async {
    final nUsed = "10";
    var nUnused = "1";
    if (this.isEnabledAutoGenerateSubaddress) nUnused = "3";

    try {
      final res = await _libwallet.addresses(walletInfo.name, nUsed, nUnused);
      final decoded = json.decode(res);
      final usedAddrs = List<String>.from(decoded["used"] as Iterable<dynamic>? ?? []);
      final unusedAddrs = List<String>.from(decoded["unused"] as Iterable<dynamic>? ?? []);
      // index is the index of the first unused address.
      final index = decoded["index"] as int? ?? 0;
      return _LibAddresses(usedAddrs, unusedAddrs, index);
    } catch (e) {
      printV(e);
      return _LibAddresses([], [], 0);
    }
  }

  Future<String> generateNewAddress(String label, {required bool setAsActive}) async {
    // NOTE: This will ignore the gap limit and may cause problems when restoring from seed if too
    // many addresses are taken and not used.
    final addr = await _libwallet.newExternalAddress(walletInfo.name) ?? '';
    if (addr == "") {
      throw DecredPayloadExecutionException("libdcrwallet returned no new address");
    }

    if (!addressesMap.containsKey(addr)) {
      addressesMap[addr] = "";
      addressInfos[0] ??= [];
      addressInfos[0]?.add(
        WalletInfoAddressInfo(
          walletInfoId: walletInfo.internalId,
          mapKey: 0,
          address: addr,
          label: label,
          accountIndex: 0,
        ),
      );
    }
    if (setAsActive) {
      selectedAddr = addr;
    }
    await saveAddressesInBox();
    return addr;
  }

  @override
  List<AddressGroup> addressListFor(ReceivePageOption type) => [
        AddressGroup(
          entries: getAddressInfos()
              .map(
                (info) => AddressEntry(
                  address: info.address,
                  label: info.label,
                  isHidden: hiddenAddresses.contains(info.address),
                ),
              )
              .toList(),
        ),
      ];

  @override
  List<ReceivePageOption> get receivePageOptions => isTestnet
      ? [
          ReceivePageOption.testnet,
          ...ReceivePageOptions.where((element) => element != ReceivePageOption.mainnet)
        ]
      : ReceivePageOptions;

  @override
  PaymentURI getPaymentUri(String amount) => DecredURI(address: address, amount: amount);
}

class _LibAddresses {
  final List<String> usedAddrs, unusedAddrs;
  final int firstUnusedAddrIndex;

  _LibAddresses(this.usedAddrs, this.unusedAddrs, this.firstUnusedAddrIndex);
}
