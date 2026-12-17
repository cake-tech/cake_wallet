import "package:cw_core/address_entry.dart";
import "package:cw_core/crypto_currency.dart";
import 'package:cw_core/payment_uris.dart';
import 'package:cw_core/receive_page_option.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_addresses.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_zcash/cw_zcash.dart';
import 'package:cw_zcash/src/zcash_taddress_rotation.dart';
import 'package:mobx/mobx.dart';
import 'package:zkool/src/rust/api/account.dart' as zkool_account;

part 'zcash_wallet_addresses.g.dart';

class ZcashWalletAddresses = ZcashWalletAddressesBase with _$ZcashWalletAddresses;

abstract class ZcashWalletAddressesBase extends WalletAddresses with Store {
  ZcashWalletAddressesBase(this.accountId, final WalletInfo walletInfo) : super(walletInfo) {
    // Not through the setter: that also runs init(), which the wallet's init() runs right after
    _addressPageType = ZcashReceivePageOption.typeFromString(walletInfo.addressPageType ?? "");
  }

  int accountId;

  static const int transparentType = 0;
  static const int shieldedSaplingType = 1;
  static const int shieldedOrchardType = 2;
  static const int unifiedType = 3;

  @observable
  String? transparentAddress;

  @observable
  String? _transparentObservableAddress;

  @observable
  String? saplingAddress;

  @observable
  String? orchardAddress;

  @observable
  String? unifiedAddress;

  @observable
  bool ironwoodActive = false;

  @action
  void setIronwoodActive(final bool active) {
    ironwoodActive = active;
  }

  @override
  @computed
  List<ReceivePageOption> get receivePageOptions {
    return [
      ...ZcashReceivePageOption.allOptionsFor(ironwood: ironwoodActive),
      ...ReceivePageOptions.where((final element) => element != ReceivePageOption.mainnet),
    ];
  }

  @override
  String get latestAddress => _addressOfType(addressPageType);

  @override
  ReceivePageOption get defaultAddressType {
    final isHardwareWallet = walletInfo.hardwareWalletType != null;
    if (addressPageType == ZcashAddressType.transparentRotated && isHardwareWallet) {
      return ZcashReceivePageOption.transparent;
    }

    if (addressPageType == ZcashAddressType.shieldedOrchard ||
        (addressPageType == ZcashAddressType.shieldedSapling && isHardwareWallet)) {
      return ZcashReceivePageOption.shieldedOrchard(ironwood: ironwoodActive);
    }

    return ZcashReceivePageOption.fromType(addressPageType);
  }

  @override
  String addressFor(ReceivePageOption type) {
    if (type is! ZcashReceivePageOption) {
      return address;
    }

    if (type.toType() == ZcashAddressType.transparentRotated && _pickedRotatedAddress != null) {
      return _pickedRotatedAddress!;
    }

    return _addressOfType(type.toType());
  }

  @override
  List<AddressGroup> addressListFor(ReceivePageOption type) {
    if (type is! ZcashReceivePageOption || type.toType() != ZcashAddressType.transparentRotated) {
      return const [];
    }

    return [
      AddressGroup(
        entries: (addressInfos[0] ?? [])
            .map(
              (info) => AddressEntry(
                id: info.mapKey,
                address: info.address,
                label: info.label,
                isHidden: hiddenAddresses.contains(info.address),
              ),
            )
            .toList(),
      ),
    ];
  }

  @override
  bool get canHideAddresses => false;

  @override
  PaymentURI paymentUriFor(ReceivePageOption type, String amount, {CryptoCurrency? token}) =>
      ZcashURI(amount: amount, address: addressFor(type));

  String? _pickedRotatedAddress;

  String _addressOfType(ZcashAddressType type) {
    switch (type) {
      case ZcashAddressType.transparent:
        return transparentAddress ?? "unknown transparentAddress";
      case ZcashAddressType.transparentRotated:
        // just to display something, after the wallet is synced the address
        // will start rotating, and since we can't rotate address until the wallet syncs
        // we can't know if some T address already got used, so we would still default to
        // the same address.
        // So.. we can
        // 1) display placeholder text (looks ugly)
        // 2) display static address
        // 3) display first address from rotated pool which is also static until synced
        // 2 seems like an obvious winner simply because it offers little to no benefit over 3
        // and is noticably less complex in implementation
        return _transparentObservableAddress ??
            transparentAddress ??
            "unknown transparentAddressRotated";
      case ZcashAddressType.shieldedSapling:
        return saplingAddress ?? "unknown saplingAddress";
      case ZcashAddressType.shieldedOrchard:
        return orchardAddress ?? "unknown orchardAddress";
      case ZcashAddressType.unifiedType:
        return unifiedAddress ?? "unknown unifiedAddress";
    }
  }

  @observable
  ZcashAddressType? _addressPageType;

  @computed
  ZcashAddressType get addressPageType => _addressPageType ?? ZcashAddressType.shieldedOrchard;

  @computed
  set addressPageType(final ZcashAddressType newZat) {
    _addressPageType = newZat;
    init();
    address = latestAddress;
  }

  @action
  Future<void> setAddressType(final ZcashAddressType type) async {
    addressPageType = ZcashReceivePageOption.typeFromString(type.toString());
    walletInfo.addressPageType = type.toString();
    await walletInfo.save();
  }

  @override
  @computed
  String get addressForExchange =>
      _transparentObservableAddress ?? transparentAddress ?? "unknown addressForExchange";

  @override
  @computed
  String get addressForBuy =>
      _transparentObservableAddress ?? transparentAddress ?? "unknown addressForBuy";

  @override
  bool containsAddress(final String address) {
    return this.address == address || addressesMap.values.contains(address);
  }

  @override
  @observable
  Set<String> hiddenAddresses = {};

  Future<void> _initAddresses() async {
    addressesMap = {};
    addressInfos = await walletInfo.getAddressInfos();
    usedAddresses = await walletInfo.getUsedAddresses();
    manualAddresses = await walletInfo.getManualAddresses();
    hiddenAddresses = await walletInfo.getHiddenAddresses();
    _address = latestAddress;
  }

  Future<void> _syncRotationHiddenAddresses() async {
    final all = (await ZcashTaddressRotation.allAddressesForAccount(accountId)).toSet();
    final used = (await ZcashTaddressRotation.usedAddressesForAccount(accountId)).toSet();
    hiddenAddresses.removeWhere(all.contains);
    hiddenAddresses.addAll(used);
  }

  @override
  Future<void> init() async {
    try {
      await _init();
    } catch (e) {
      printV("init failed, retrying in 2 seconds");
      printV(e);
      await Future.delayed(Duration(seconds: 2));
      await init();
    }
  }

  static bool isPlaceholderAddress(final String? address) =>
      address == null || address.isEmpty || address.startsWith('unknown ');

  String _resolvedWalletInfoAddress() {
    for (final candidate in [unifiedAddress, orchardAddress, saplingAddress, transparentAddress]) {
      if (!isPlaceholderAddress(candidate)) {
        return candidate!;
      }
    }
    return latestAddress;
  }

  bool get canRotateTransparentAddress => walletInfo.hardwareWalletType == null;

  Future<void> _init() async {
    await _initAddresses();

    final addr = await ZcashWalletBase.runWithCoin(
      accountId: accountId,
      func: (final coin) => zkool_account.getAddresses(c: coin, uaPools: 7, account: accountId),
    );

    transparentAddress = addr.taddr ?? 'unknown addr.taddr';
    saplingAddress = addr.saddr ?? 'unknown addr.saddr';
    orchardAddress = addr.oaddr ?? 'unknown addr.oaddr';
    unifiedAddress = addr.ua ?? 'unknown addr.ua';
    if (canRotateTransparentAddress) {
      _transparentObservableAddress = await ZcashTaddressRotation.addressForAccount(accountId);
      final rotationAddrs = await ZcashTaddressRotation.allAddressesForAccount(accountId);
      addressInfos = {
        0: [
          for (int i = 0; i < rotationAddrs.length; i++)
            WalletInfoAddressInfo(
              walletInfoId: walletInfo.internalId,
              mapKey: i + 1,
              accountIndex: 0,
              address: rotationAddrs[i],
              label: "",
            ),
        ],
      };
      await _syncRotationHiddenAddresses();
    }
    await _applyAddressForCurrentType();

    if (isPlaceholderAddress(walletInfo.address)) {
      final resolved = _resolvedWalletInfoAddress();
      if (!isPlaceholderAddress(resolved)) {
        walletInfo.address = resolved;
        await walletInfo.save();
      }
    }

    await saveAddressesInBox();
  }

  Future<void> refreshRotationAddresses() async {
    if (!canRotateTransparentAddress) return;
    _transparentObservableAddress = await ZcashTaddressRotation.addressForAccount(accountId);
    final rotationAddrs = await ZcashTaddressRotation.allAddressesForAccount(accountId);
    addressInfos = {
      0: [
        for (int i = 0; i < rotationAddrs.length; i++)
          WalletInfoAddressInfo(
            walletInfoId: walletInfo.internalId,
            mapKey: i + 1,
            accountIndex: 0,
            address: rotationAddrs[i],
            label: "",
          ),
      ],
    };
    await _syncRotationHiddenAddresses();
    if (hiddenAddresses.contains(_pickedRotatedAddress)) {
      _pickedRotatedAddress = null;
    }
    await _applyAddressForCurrentType();
    await _persistAddressForExchange();
  }

  Future<void> _persistAddressForExchange() async {
    final addr = addressForExchange;
    if (isPlaceholderAddress(addr)) return;
    await walletInfo.setAddresses({addr: 'transparent'});
  }

  Future<void> _applyAddressForCurrentType() async {
    if (_addressPageType == ZcashAddressType.transparentRotated && canRotateTransparentAddress) {
      final all = await ZcashTaddressRotation.allAddressesForAccount(accountId);
      final used = await ZcashTaddressRotation.usedAddressesForAccount(accountId);
      if (all.contains(address) && !used.contains(address)) {
        return;
      }
      final addr = await ZcashTaddressRotation.addressForAccount(accountId);
      if (addr != null) {
        _address = addr;
      }
      return;
    }
    _address = latestAddress;
  }

  @observable
  late String _address = latestAddress;

  @computed
  String get address {
    return _address;
  }

  void set address(final String _$address) {
    if (addressInfos[0]?.any((info) => info.address == _$address) ?? false) {
      _pickedRotatedAddress = _$address;
      if (addressPageType != ZcashAddressType.transparentRotated) {
        return;
      }
    }
    _address = _$address;
  }

  @override
  String get primaryAddress => address;

  @override
  Future<void> saveAddressesInBox() async {
    try {
      if (!isPlaceholderAddress(address)) {
        walletInfo.address = address;
      }
      await walletInfo.setAddresses({});
      await _persistAddressForExchange();
      await walletInfo.setAddressInfos(addressInfos);
      await walletInfo.setUsedAddresses(usedAddresses.toList());
      await walletInfo.setHiddenAddresses(hiddenAddresses.toList());
      await walletInfo.setManualAddresses(manualAddresses.toList());
      await walletInfo.save();
      await _initAddresses();
      if (canRotateTransparentAddress) {
        await _syncRotationHiddenAddresses();
      }
    } catch (e) {
      printV("Error saving addresses: $e");
    }
  }

  @override
  Future<void> updateAddressesInBox() async {
    await _initAddresses();
  }

  @override
  Map<String, String> get usableAddressesMap => addressesMap;

  @override
  Map<String, String> get usableAllAddressesMap => allAddressesMap;

  List<WalletInfoAddressInfo> getAddressInfos() {
    if (addressPageType != ZcashAddressType.transparentRotated) {
      return [];
    }
    return addressInfos[0] ?? [];
  }

  @override
  PaymentURI getPaymentUri(final String amount) => ZcashURI(amount: amount, address: address);
}
