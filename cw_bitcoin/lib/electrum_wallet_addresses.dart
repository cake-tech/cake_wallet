import 'dart:async' show Zone;
import 'dart:io' show Platform;
import 'dart:math';
import "package:collection/collection.dart";

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:breez_sdk_spark_flutter/breez_sdk_spark.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_unspent.dart';
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_wallet_exceptions.dart";
import 'package:cw_bitcoin/lightning/lightning_addres_type.dart';
import 'package:cw_bitcoin/lightning/lightning_wallet.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/pathForWallet.dart';
import 'package:cw_bitcoin/electrum_derivations.dart';
import 'package:cw_core/unspent_coin_type.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_addresses.dart';
import 'package:cw_core/generate_name.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:mobx/mobx.dart';

part 'electrum_wallet_addresses.g.dart';

class UnsupportedAddressTypeForAccountException extends CakeException {
  UnsupportedAddressTypeForAccountException(super.message);
}

abstract class ElectrumWalletAddresses = ElectrumWalletAddressesBase with _$ElectrumWalletAddresses;

const List<BitcoinAddressType> BITCOIN_ADDRESS_TYPES = [
  SegwitAddresType.p2wpkh,
  P2pkhAddressType.p2pkh,
  SegwitAddresType.p2tr,
  SegwitAddresType.p2wsh,
  P2shAddressType.p2wpkhInP2sh,
];

const List<BitcoinAddressType> LEGACY_DUPLICATE_ADDRESS_TYPES = [
  SegwitAddresType.p2wpkh,
  SegwitAddresType.p2wsh,
];

const List<BitcoinAddressType> LITECOIN_ADDRESS_TYPES = [
  SegwitAddresType.p2wpkh,
  SegwitAddresType.mweb,
];

const List<BitcoinAddressType> BITCOIN_CASH_ADDRESS_TYPES = [
  P2pkhAddressType.p2pkh,
];

const List<BitcoinAddressType> DOGECOIN_ADDRESS_TYPES = [
  P2pkhAddressType.p2pkh,
];

const List<BitcoinAddressType> EXTRA_ACCOUNT_ADDRESS_TYPES = [SegwitAddresType.p2wpkh];

/// The index after the highest one on [branch] (0 when it's empty): where discovery continues.
/// Counting the records instead falls short when lower indexes are missing, and runs ahead when an
/// index appears twice.
int nextIndexOf(Iterable<BaseBitcoinAddressRecord> branch) =>
    branch.fold(-1, (int highest, record) => max(highest, record.index)) + 1;

/// The lowest index not in [takenIndexes]: where a new address goes, so a branch grows without gaps.
int firstFreeIndex(Set<int> takenIndexes) {
  var index = 0;
  while (takenIndexes.contains(index)) {
    index++;
  }
  return index;
}

abstract class ElectrumWalletAddressesBase extends WalletAddresses with Store {
  ElectrumWalletAddressesBase(
    WalletInfo walletInfo, {
    required this.accounts,
    required this.network,
    required this.isHardwareWallet,
    List<BitcoinAddressRecord>? initialAddresses,
    Map<String, int>? initialRegularAddressIndex,
    Map<String, int>? initialChangeAddressIndex,
    List<BitcoinSilentPaymentAddressRecord>? initialSilentAddresses,
    int initialSilentAddressIndex = 0,
    List<BitcoinAddressRecord>? initialMwebAddresses,
    Bip32Slip10Secp256k1? masterHd,
    BitcoinAddressType? initialAddressPageType,
    this.currentAccountIndex = 0,
    this.lightningWallet,
  })  : _addresses = ObservableList<BitcoinAddressRecord>.of((initialAddresses ?? []).toSet()),
        addressesByReceiveType =
            ObservableList<BaseBitcoinAddressRecord>.of((<BitcoinAddressRecord>[]).toSet()),
        receiveAddresses = ObservableList<BitcoinAddressRecord>.of((initialAddresses ?? [])
            .where((addressRecord) => !addressRecord.isHidden && !addressRecord.isUsed)
            .toSet()),
        changeAddresses = ObservableList<BitcoinAddressRecord>.of((initialAddresses ?? [])
            .where((addressRecord) => addressRecord.isHidden && !addressRecord.isUsed)
            .toSet()),
        currentReceiveAddressIndexByType = initialRegularAddressIndex ?? {},
        currentChangeAddressIndexByType = initialChangeAddressIndex ?? {},
        silentAddresses = ObservableList<BitcoinSilentPaymentAddressRecord>.of(
            (initialSilentAddresses ?? []).toSet()),
        currentSilentAddressIndex = initialSilentAddressIndex,
        mwebAddresses =
            ObservableList<BitcoinAddressRecord>.of((initialMwebAddresses ?? []).toSet()),
        lockedReceiveAddressByType = ObservableMap<BitcoinAddressType, String>(),
        lightningAddress = lightningWallet?.cachedAddress,
        _hasSeed = masterHd != null,
        super(walletInfo) {
    _addressPageType = _resolveInitialAddressPageType(initialAddressPageType);
    if (masterHd != null) {
      final silentPaymentsHd = masterHd.derivePath(SILENT_PAYMENTS_ACCOUNT_PATH);

      silentAddress = SilentPaymentOwner.fromPrivateKeys(
        b_scan: ECPrivate.fromHex(
            silentPaymentsHd.derivePath(SILENT_PAYMENTS_SCAN_SUBPATH).privateKey.toHex()),
        b_spend: ECPrivate.fromHex(
            silentPaymentsHd.derivePath(SILENT_PAYMENTS_SPEND_SUBPATH).privateKey.toHex()),
        network: network,
      );

      // Clean the Silent Payment Addresses if the initial addresses are the old SP Addresses
      if (!silentAddresses
          .any((addr) => addr.index == 0 && addr.address == silentAddress.toString())) {
        silentAddresses.clear();
      }

      if (!silentAddresses.any((addr) => addr.index == 0 && addr.isHidden == false))
        silentAddresses.add(BitcoinSilentPaymentAddressRecord(
          silentAddress.toString(),
          index: 0,
          isHidden: false,
          name: "",
          silentPaymentTweak: null,
          network: network,
          type: SilentPaymentsAddresType.p2sp,
        ));
      for (var i = 0; i < 5; i++) {
        if (!silentAddresses.any((addr) => addr.index == i && addr.isHidden == (i == 0)))
          silentAddresses.add(BitcoinSilentPaymentAddressRecord(
            silentAddress!.toLabeledSilentPaymentAddress(i).toString(),
            index: i,
            isHidden: i == 0,
            name: "",
            silentPaymentTweak: BytesUtils.toHexString(silentAddress!.generateLabel(i)),
            network: network,
            type: SilentPaymentsAddresType.p2sp,
          ));
      }
    }
    updateAddressesByMatch();
  }

  static const defaultReceiveAddressesCount = 22;
  static const defaultChangeAddressesCount = 17;
  static const gap = 20;

  final ObservableList<BitcoinAddressRecord> _addresses;
  final ObservableList<BaseBitcoinAddressRecord> addressesByReceiveType;
  final ObservableList<BitcoinAddressRecord> receiveAddresses;
  final ObservableList<BitcoinAddressRecord> changeAddresses;

  // TODO: add this variable in `bitcoin_wallet_addresses` and just add a cast in cw_bitcoin to use it
  final ObservableList<BitcoinSilentPaymentAddressRecord> silentAddresses;

  // TODO: add this variable in `litecoin_wallet_addresses` and just add a cast in cw_bitcoin to use it
  final ObservableList<BitcoinAddressRecord> mwebAddresses;
  final BasedUtxoNetwork network;
  final ElectrumAccounts accounts;

  final bool isHardwareWallet;
  final bool _hasSeed;
  LightningWallet? lightningWallet;

  @observable
  int currentAccountIndex;

  @observable
  ObservableMap<BitcoinAddressType, String> lockedReceiveAddressByType;

  @observable
  SilentPaymentOwner? silentAddress;

  @observable
  late BitcoinAddressType _addressPageType;

  @computed
  BitcoinAddressType get addressPageType => _addressPageType;

  @observable
  String? activeSilentAddress;

  @observable
  String? lightningAddress;

  @computed
  List<BitcoinAddressRecord> get allAddresses => _addresses;

  @observable
  bool addressRefreshToggle = false;

  @action
  String getFreshAddress() {
    addressRefreshToggle = !addressRefreshToggle;
    return address;
  }

  @override
  String get addressForExchange => getFreshAddress();

  @override
  @computed
  String get address {
    final _ = addressRefreshToggle;
    if (addressPageType == SilentPaymentsAddresType.p2sp) {
      if (activeSilentAddress != null) {
        return activeSilentAddress!;
      }

      return silentAddress.toString();
    }

    if (addressPageType == LightningAddressType.p2l) {
      return lightningAddress ??
          "Error: Unable to fetch your Lightning address, please check your network connection.";
    }

    if (!_isAddressTypeSupportedForAccount(addressPageType, currentAccountIndex)) {
      printV("addressPageType $addressPageType is not supported for account $currentAccountIndex");
      return "";
    }

    final typeMatchingAddressesAll = _addresses
        .where((addr) =>
            _isCurrentAccountAddress(addr) && !addr.isHidden && _isAddressPageTypeMatch(addr))
        .toList();

    // Prefer standard derivation addresses for the current/active address,
    // but keep legacy addresses present in the overall address lists.
    final typeMatchingAddresses = <BitcoinAddressRecord>[
      ...typeMatchingAddressesAll.where((a) => !a.isLegacyDerivation),
      ...typeMatchingAddressesAll.where((a) => a.isLegacyDerivation),
    ];

    final typeMatchingReceiveAddressesAll = typeMatchingAddressesAll
        .where((addr) => !addr.isUsed && !hiddenAddresses.contains(addr.address))
        .toList();
    final typeMatchingReceiveAddresses = <BitcoinAddressRecord>[
      ...typeMatchingReceiveAddressesAll.where((a) => !a.isLegacyDerivation),
      ...typeMatchingReceiveAddressesAll.where((a) => a.isLegacyDerivation),
    ];

    if (!isEnabledAutoGenerateSubaddress) {
      if (previousAddressRecord != null && previousAddressRecord!.type == addressPageType) {
        return previousAddressRecord!.address;
      }

      if (typeMatchingAddresses.isNotEmpty) {
        return typeMatchingAddresses.first.address;
      }

      return generateNewAddress().address;
    }

    if (typeMatchingAddresses.isEmpty || typeMatchingReceiveAddresses.isEmpty) {
      return generateNewAddress().address;
    }

    final locked = lockedReceiveAddressByType[addressPageType];
    if (locked != null && !hiddenAddresses.contains(locked)) return locked;

    final prev = previousAddressRecord;
    if (prev != null &&
        _isCurrentAccountAddress(prev) &&
        prev.type == addressPageType &&
        !prev.isUsed &&
        !prev.isLegacyDerivation &&
        !hiddenAddresses.contains(prev.address)) {
      return prev.address;
    }

    return typeMatchingReceiveAddresses.first.address;
  }

  @observable
  bool isEnabledAutoGenerateSubaddress = true;

  @override
  set address(String addr) {
    if (addr == "Silent Payments" && SilentPaymentsAddresType.p2sp != addressPageType) {
      return;
    }
    if (addressPageType == SilentPaymentsAddresType.p2sp) {
      final selected = silentAddresses.firstWhere((addressRecord) => addressRecord.address == addr);

      if (selected.silentPaymentTweak != null && silentAddress != null) {
        activeSilentAddress =
            silentAddress!.toLabeledSilentPaymentAddress(selected.index).toString();
      } else {
        activeSilentAddress = silentAddress!.toString();
      }
      return;
    }
    try {
      final addressRecord = _addresses.firstWhere(
        (addressRecord) => addressRecord.address == addr && !addressRecord.isLegacyDerivation,
        orElse: () => _addresses.firstWhere((r) => r.address == addr),
      );

      lockedReceiveAddressByType.remove(addressPageType);

      previousAddressRecord = addressRecord;
      receiveAddresses.remove(addressRecord);
      receiveAddresses.insert(0, addressRecord);

      if (isEnabledAutoGenerateSubaddress &&
          addressRecord.isUsed &&
          addressRecord.type == addressPageType) {
        lockedReceiveAddressByType[addressPageType] = addr;
      }
    } catch (e) {
      printV("ElectrumWalletAddressBase: set address ($addr): $e");
    }
  }

  @action
  void clearLockIfMatches(BitcoinAddressType type, String address) {
    final locked = lockedReceiveAddressByType[type];
    if (locked != null && locked == address) {
      lockedReceiveAddressByType.remove(type);
    }
  }

  @override
  String get primaryAddress {
    if (addressPageType == SilentPaymentsAddresType.p2sp) {
      return silentAddress?.toString() ?? '';
    }

    return _firstReceiveAddressForType(addressPageType);
  }

  String get payjoinCompatibleAddress {
    final addrType = (addressPageType == SilentPaymentsAddresType.p2sp ||
            addressPageType == LightningAddressType.p2l)
        ? SegwitAddresType.p2wpkh
        : addressPageType;

    return _firstReceiveAddressForType(addrType);
  }

  String? get unusedSegwitAddress => allAddresses
      .firstWhereOrNull(
        (record) =>
            !record.isUsed &&
            !record.isLegacyDerivation &&
            record.type == SegwitAddresType.p2wpkh &&
            record.accountIndex == currentAccountIndex,
      )
      ?.address;

  String _firstReceiveAddressForType(BitcoinAddressType addrType) {
    final hd = accounts.receiveHd(currentAccountIndex, addrType);
    if (hd == null) return "";

    return getAddress(index: 0, hd: hd, addressType: addrType);
  }

  Map<String, int> currentReceiveAddressIndexByType;

  int get currentReceiveAddressIndex =>
      currentReceiveAddressIndexByType[_addressPageType.toString()] ?? 0;

  void set currentReceiveAddressIndex(int index) =>
      currentReceiveAddressIndexByType[_addressPageType.toString()] = index;

  Map<String, int> currentChangeAddressIndexByType;

  int get currentChangeAddressIndex =>
      currentChangeAddressIndexByType[_addressPageType.toString()] ?? 0;

  void set currentChangeAddressIndex(int index) =>
      currentChangeAddressIndexByType[_addressPageType.toString()] = index;

  int currentSilentAddressIndex;

  @observable
  BitcoinAddressRecord? previousAddressRecord;

  @computed
  int get totalCountOfReceiveAddresses => addressesByReceiveType.fold(0, (acc, addressRecord) {
        if (!addressRecord.isHidden) {
          return acc + 1;
        }
        return acc;
      });

  @computed
  int get totalCountOfChangeAddresses => addressesByReceiveType.fold(0, (acc, addressRecord) {
        if (addressRecord.isHidden) {
          return acc + 1;
        }
        return acc;
      });

  @override
  Future<void> init() async {
    await _checkDerivations();

    if (walletInfo.type == WalletType.bitcoinCash) {
      await _generateInitialAddresses(type: P2pkhAddressType.p2pkh);
    } else if (walletInfo.type == WalletType.litecoin) {
      await _generateInitialAddresses(type: SegwitAddresType.p2wpkh);
      if ((Platform.isAndroid || Platform.isIOS) && !isHardwareWallet) {
        await _generateInitialAddresses(type: SegwitAddresType.mweb);
      }
    } else if (walletInfo.type == WalletType.dogecoin) {
      await _generateInitialAddresses(type: P2pkhAddressType.p2pkh);
    } else if (walletInfo.type == WalletType.bitcoin) {
      for (final accountIndex in accounts.indexes) {

        await prepareAccountAddresses(
          accountIndex,
          types: accounts[accountIndex]!.supportedTypes,
          includeLegacy: accountIndex == 0,
        );
      }
    }

    updateAddressesByMatch();
    updateReceiveAddresses();
    updateChangeAddresses();
    await _validateAddresses();
    await updateAddressesInBox();

    if (currentReceiveAddressIndex >= receiveAddresses.length) {
      currentReceiveAddressIndex = 0;
    }

    if (currentChangeAddressIndex >= changeAddresses.length) {
      currentChangeAddressIndex = 0;
    }
  }

  @action
  Future<BitcoinAddressRecord> getChangeAddress({
    List<BitcoinUnspent>? inputs,
    List<BitcoinOutput>? outputs,
    UnspentCoinType coinTypeToSpendFrom = UnspentCoinType.any,
    bool spendsTaproot = false,
  }) async {
    if (spendsTaproot && _hasTaprootChange) {
      return _taprootChangeAddress();
    }

    updateChangeAddresses();

    if (changeAddresses.isEmpty) {
      final changeType =
          walletInfo.type == WalletType.bitcoin || addressPageType == SegwitAddresType.mweb
              ? SegwitAddresType.p2wpkh
              : addressPageType;
      final takenIndexes = _takenStandardIndexes(
        isHidden: true,
        type: changeType,
        accountIndex: currentAccountIndex,
      );

      final newAddresses = await _createNewAddresses(
        gap,
        startIndex: firstFreeIndex(takenIndexes),
        isHidden: true,
        type: changeType,
        accountIndex: currentAccountIndex,
      );

      addAddresses(newAddresses);
    }

    if (currentChangeAddressIndex >= changeAddresses.length) {
      currentChangeAddressIndex = 0;
    }

    updateChangeAddresses();
    final address = changeAddresses[currentChangeAddressIndex];
    currentChangeAddressIndex += 1;
    return address;
  }

  static const _taprootChangeIndexKey = "P2TR change";

  bool get _hasTaprootChange =>
      walletInfo.type == WalletType.bitcoin &&
      _hasSeed &&
      !isHardwareWallet &&
      _isAddressTypeSupportedForAccount(SegwitAddresType.p2tr, currentAccountIndex) &&
      _taprootChangeHasOwnKeys;

  /// The wallet's own chain (Electrum seeds, BIP86 paths) holds the keys of every address type.
  bool get _taprootChangeHasOwnKeys => !_legacyIsStandardChain(
        SegwitAddresType.p2tr,
        isHidden: true,
        accountIndex: currentAccountIndex,
      );

  Future<BitcoinAddressRecord> _taprootChangeAddress() async {
    List<BitcoinAddressRecord> unusedChange() => _addresses
        .where(
          (record) =>
              _isCurrentAccountAddress(record) &&
              record.type == SegwitAddresType.p2tr &&
              record.isHidden &&
              !record.isUsed &&
              _isOnStandardChain(record),
        )
        .sortedBy<num>((record) => record.index);

    var candidates = unusedChange();
    if (candidates.isEmpty) {
      final takenIndexes = _takenStandardIndexes(
        isHidden: true,
        type: SegwitAddresType.p2tr,
        accountIndex: currentAccountIndex,
      );
      final newAddresses = await _createNewAddresses(
        gap,
        startIndex: firstFreeIndex(takenIndexes),
        isHidden: true,
        type: SegwitAddresType.p2tr,
        accountIndex: currentAccountIndex,
      );
      addAddresses(newAddresses);
      candidates = unusedChange();
    }

    final next = currentChangeAddressIndexByType[_taprootChangeIndexKey] ?? 0;
    final index = next < candidates.length ? next : 0;
    currentChangeAddressIndexByType[_taprootChangeIndexKey] = index + 1;
    return candidates[index];
  }

  bool _isCurrentAccountAddress(BitcoinAddressRecord addressRecord) =>
      addressRecord.accountIndex == currentAccountIndex;

  Map<String, String> get labels {
    final G = ECPublic.fromBytes(BigintUtils.toBytes(Curves.generatorSecp256k1.x, length: 32));
    final labels = <String, String>{};
    for (int i = 0; i < silentAddresses.length; i++) {
      final silentAddressRecord = silentAddresses[i];
      final silentPaymentTweak = silentAddressRecord.silentPaymentTweak;

      if (silentPaymentTweak != null &&
          SilentPaymentAddress.regex.hasMatch(silentAddressRecord.address)) {
        labels[G
            .tweakMul(BigintUtils.fromBytes(BytesUtils.fromHexString(silentPaymentTweak)))
            .toHex()] = silentPaymentTweak;
      }
    }
    return labels;
  }

  Future<void> prepareAccountAddresses(
    int accountIndex, {
    List<BitcoinAddressType> types = BITCOIN_ADDRESS_TYPES,
    bool includeLegacy = false,
  }) async {
    for (final type in types) {
      final shouldSkipHardwareWalletType = isHardwareWallet && type != SegwitAddresType.p2wpkh;

      if (shouldSkipHardwareWalletType) continue;

      await _generateInitialAddresses(accountIndex: accountIndex, type: type);

      // Legacy derivation for these types is identical to the standard one.
      if (includeLegacy && !LEGACY_DUPLICATE_ADDRESS_TYPES.contains(type)) {
        await _generateInitialAddresses(
          accountIndex: accountIndex,
          type: type,
          isLegacyDerivation: true,
        );
      }
    }
  }

  @action
  BaseBitcoinAddressRecord generateNewAddress({String label = ''}) {
    if (addressPageType is LightningAddressType) {
      throw ArgumentError("Lightning addresses cannot be rotated");
    }

    if (addressPageType == SilentPaymentsAddresType.p2sp && silentAddress != null) {
      final currentSilentAddressIndex = silentAddresses
              .where((addressRecord) => addressRecord.type != SegwitAddresType.p2tr)
              .length -
          1;

      this.currentSilentAddressIndex = currentSilentAddressIndex;

      final address = BitcoinSilentPaymentAddressRecord(
        silentAddress!.toLabeledSilentPaymentAddress(currentSilentAddressIndex).toString(),
        index: currentSilentAddressIndex,
        isHidden: false,
        name: label,
        silentPaymentTweak:
            BytesUtils.toHexString(silentAddress!.generateLabel(currentSilentAddressIndex)),
        network: network,
        type: SilentPaymentsAddresType.p2sp,
      );

      silentAddresses.add(address);
      Future.delayed(Duration.zero, () => updateAddressesByMatch());

      return address;
    }

    final newAddressIndex = firstFreeIndex(
      _takenStandardIndexes(
        isHidden: false,
        type: addressPageType,
        accountIndex: currentAccountIndex,
      ),
    );

    final hd = _hdForAddressGeneration(
      isHidden: false,
      type: addressPageType,
      isLegacyDerivation: false,
      accountIndex: currentAccountIndex,
    );
    final address = BitcoinAddressRecord(
      getAddress(index: newAddressIndex, hd: hd, addressType: addressPageType),
      index: newAddressIndex,
      accountIndex: currentAccountIndex,
      isHidden: false,
      isHiddenChecked: true,
      isDerivationChecked: true,
      isLegacyDerivation: false,
      name: label,
      type: addressPageType,
      network: network,
    );
    Future.delayed(Duration.zero, () {
      _addresses.add(address);
      updateAddressesByMatch();
    });
    return address;
  }

  String getAddress({
    required int index,
    required Bip32Slip10Secp256k1 hd,
    BitcoinAddressType? addressType,
  }) =>
      '';

  Future<String> getAddressAsync({
    required int index,
    required Bip32Slip10Secp256k1 hd,
    BitcoinAddressType? addressType,
  }) async =>
      getAddress(index: index, hd: hd, addressType: addressType);

  void addBitcoinAddressTypes(String activeAddress) {
    final lastP2wpkh = _addresses
        .where(
          (addressRecord) =>
              _isUnusedReceiveAddressByType(addressRecord, SegwitAddresType.p2wpkh) &&
              !addressRecord.isLegacyDerivation,
        )
        .lastOrNull;
    if (lastP2wpkh != null) {
      if (lastP2wpkh.address != activeAddress) {
        addressesMap[lastP2wpkh.address] = 'P2WPKH';
      } else {
        addressesMap[activeAddress] = 'Active - P2WPKH';
      }
    }

    final lastP2pkh = _addresses.firstWhereOrNull(
            (addressRecord) => _isUnusedReceiveAddressByType(addressRecord, P2pkhAddressType.p2pkh));
    if (lastP2pkh != null) {
      if (lastP2pkh.address != activeAddress) {
        addressesMap[lastP2pkh.address] = 'P2PKH';
      } else {
        addressesMap[activeAddress] = 'Active - P2PKH';
      }
    }

    final lastP2sh = _addresses.firstWhereOrNull((addressRecord) =>
        _isUnusedReceiveAddressByType(addressRecord, P2shAddressType.p2wpkhInP2sh));
    if (lastP2sh != null) {
      if (lastP2sh.address != activeAddress) {
        addressesMap[lastP2sh.address] = 'P2SH';
      } else {
        addressesMap[activeAddress] = 'Active - P2SH';
      }
    }

    final lastP2tr = _addresses.firstWhereOrNull(
            (addressRecord) => _isUnusedReceiveAddressByType(addressRecord, SegwitAddresType.p2tr));
    if (lastP2tr != null) {
      if (lastP2tr.address != activeAddress) {
        addressesMap[lastP2tr.address] = 'P2TR';
      } else {
        addressesMap[activeAddress] = 'Active - P2TR';
      }
    }

    final lastP2wsh = _addresses.firstWhereOrNull(
      (addressRecord) =>
          _isUnusedReceiveAddressByType(addressRecord, SegwitAddresType.p2wsh) &&
          !addressRecord.isLegacyDerivation,
    );
    if (lastP2wsh != null) {
      if (lastP2wsh.address != activeAddress) {
        addressesMap[lastP2wsh.address] = 'P2WSH';
      } else {
        addressesMap[activeAddress] = 'Active - P2WSH';
      }
    }

    final firstSilentAddressRecord = silentAddresses.firstOrNull;
    if (firstSilentAddressRecord != null) {
      if (firstSilentAddressRecord.address != activeAddress) {
        addressesMap[firstSilentAddressRecord.address] = firstSilentAddressRecord.name.isEmpty
            ? "Silent Payments"
            : "Silent Payments - ${firstSilentAddressRecord.name}";
      } else {
        addressesMap[activeAddress] = 'Active - Silent Payments';
      }
    }

    if (lightningAddress != null) {
      if (lightningAddress != activeAddress) {
        addressesMap[lightningAddress!] = 'LN';
      } else {
        addressesMap[activeAddress] = 'Active - LN';
      }
    }
  }

  void addLitecoinAddressTypes() {
    final lastP2wpkh = _addresses
        .where(
          (addressRecord) =>
              _isUnusedReceiveAddressByType(addressRecord, SegwitAddresType.p2wpkh) &&
              !addressRecord.isLegacyDerivation,
        )
        .lastOrNull;
    if (lastP2wpkh != null) {
      if (lastP2wpkh.address != address) {
        addressesMap[lastP2wpkh.address] = 'P2WPKH';
      } else {
        addressesMap[address] = 'Active - P2WPKH';
      }
    }

    final lastMweb = _addresses.firstWhere(
        (addressRecord) => _isUnusedReceiveAddressByType(addressRecord, SegwitAddresType.mweb));
    if (lastMweb.address != address) {
      addressesMap[lastMweb.address] = 'MWEB';
    } else {
      addressesMap[address] = 'Active - MWEB';
    }
  }

  void addP2PKHAddressTypes() {
    final lastP2pkh = _addresses.firstWhere(
        (addressRecord) => _isUnusedReceiveAddressByType(addressRecord, P2pkhAddressType.p2pkh));
    if (lastP2pkh.address != address) {
      addressesMap[lastP2pkh.address] = 'P2PKH';
    } else {
      addressesMap[address] = 'Active - P2PKH';
    }
  }

  @override
  Future<void> updateAddressesInBox() async {
    try {
      addressesMap.clear();
      final activeAddress = addressPageType == LightningAddressType.p2l ||
              addressPageType == SilentPaymentsAddresType.p2sp
          ? addressForBuy
          : address;
      addressesMap[activeAddress] = 'Active';

      allAddressesMap.clear();
      _addresses.forEach((addressRecord) {
        allAddressesMap[addressRecord.address] = addressRecord.name;
      });

      switch (walletInfo.type) {
        case WalletType.bitcoin:
          addBitcoinAddressTypes(activeAddress);
          break;
        case WalletType.litecoin:
          addLitecoinAddressTypes();
          break;
        case WalletType.bitcoinCash:
          addP2PKHAddressTypes();
          break;
        case WalletType.dogecoin:
          addP2PKHAddressTypes();
          break;
        default:
          break;
      }

      await saveAddressesInBox();
    } catch (e) {
      printV("updateAddresses $e");
    }
  }

  @action
  void updateAddress(String address, String label) {
    BaseBitcoinAddressRecord? foundAddress;
    _addresses.forEach((addressRecord) {
      if (addressRecord.address == address) {
        foundAddress = addressRecord;
      }
    });
    silentAddresses.forEach((addressRecord) {
      if (addressRecord.address == address) {
        foundAddress = addressRecord;
      }
    });
    mwebAddresses.forEach((addressRecord) {
      if (addressRecord.address == address) {
        foundAddress = addressRecord;
      }
    });

    if (foundAddress != null) {
      foundAddress!.setNewName(label);

      if (foundAddress is BitcoinAddressRecord) {
        final index = _addresses.indexOf(foundAddress);
        _addresses.remove(foundAddress);
        _addresses.insert(index, foundAddress as BitcoinAddressRecord);
      } else {
        final index = silentAddresses.indexOf(foundAddress as BitcoinSilentPaymentAddressRecord);
        silentAddresses.remove(foundAddress);
        silentAddresses.insert(index, foundAddress as BitcoinSilentPaymentAddressRecord);
      }
    }
  }

  @action
  void updateAddressesByMatch() {
    if (addressPageType == SilentPaymentsAddresType.p2sp) {
      addressesByReceiveType.clear();
      addressesByReceiveType.addAll(silentAddresses);
      return;
    }

    addressesByReceiveType.clear();
    addressesByReceiveType.addAll(
      _addresses
          .where((addressRecord) =>
              _isCurrentAccountAddress(addressRecord) && _isAddressPageTypeMatch(addressRecord))
          .toList(),
    );
  }

  @action
  void updateReceiveAddresses() {
    receiveAddresses.removeRange(0, receiveAddresses.length);
    final newAddresses = _addresses.where((addressRecord) =>
        _isCurrentAccountAddress(addressRecord) &&
        !addressRecord.isHidden &&
        !addressRecord.isUsed);
    receiveAddresses.addAll(newAddresses);
  }

  @action
  void updateChangeAddresses() {
    changeAddresses.removeRange(0, changeAddresses.length);
    final newAddresses = _addresses.where((addressRecord) =>
        _isCurrentAccountAddress(addressRecord) &&
        addressRecord.isHidden &&
        !addressRecord.isUsed &&
        addressRecord.type != SegwitAddresType.mweb &&
        // TODO: feature to change change address type. For now fixed to p2wpkh, the cheapest type
        (walletInfo.type != WalletType.bitcoin || addressRecord.type == SegwitAddresType.p2wpkh) &&
        _isOnStandardChain(addressRecord));
    changeAddresses.addAll(newAddresses);
  }

  @action
  Future<void> discoverAddresses(
    List<BitcoinAddressRecord> addressList,
    bool isHidden,
    Future<String?> Function(BitcoinAddressRecord) getAddressHistory, {
    BitcoinAddressType type = SegwitAddresType.p2wpkh,
    required bool isLegacyDerivation,
    int accountIndex = 0,
  }) async {
    final newAddresses = await _createNewAddresses(
      gap,
      startIndex: nextIndexOf(addressList),
      isHidden: isHidden,
      isLegacyDerivation: isLegacyDerivation,
      type: type,
      accountIndex: accountIndex,
    );

    addAddresses(newAddresses);
    addressList.addAll(newAddresses);

    final addressesWithHistory = await Future.wait(newAddresses.map(getAddressHistory));
    final isLastAddressUsed = addressesWithHistory.last != null;

    if (isLastAddressUsed) {
      await discoverAddresses(
        addressList,
        isHidden,
        getAddressHistory,
        type: type,
        isLegacyDerivation: isLegacyDerivation,
        accountIndex: accountIndex,
      );
    }
  }

  @action
  Future<List<BitcoinAddressRecord>> discoverAddressesBatch(
    List<BitcoinAddressRecord> addressList,
    bool isHidden,
    Future<Set<String>> Function(List<BitcoinAddressRecord>) getUsedAddresses, {
    BitcoinAddressType type = SegwitAddresType.p2wpkh,
    required bool isLegacyDerivation,
    int accountIndex = 0,
  }) async {
    final newAddresses = await _createNewAddresses(
      gap,
      startIndex: nextIndexOf(addressList),
      isHidden: isHidden,
      type: type,
      isLegacyDerivation: isLegacyDerivation,
      accountIndex: accountIndex,
    );
    addAddresses(newAddresses);

    final usedAddresses = await getUsedAddresses(newAddresses);

    final hasUsedAddressInGap =
        newAddresses.any((addressRecord) => usedAddresses.contains(addressRecord.address));

    if (!hasUsedAddressInGap) {
      return newAddresses;
    }

    final updatedAddressList = [...addressList, ...newAddresses];

    final moreNewAddresses = await discoverAddressesBatch(
      updatedAddressList,
      isHidden,
      getUsedAddresses,
      type: type,
      isLegacyDerivation: isLegacyDerivation,
      accountIndex: accountIndex,
    );

    return [...newAddresses, ...moreNewAddresses];
  }

  Future<void> _generateInitialAddresses({
    BitcoinAddressType type = SegwitAddresType.p2wpkh,
    bool isLegacyDerivation = false,
    int accountIndex = 0,
  }) async {
    if (isLegacyDerivation && accountIndex != 0) return;

    for (final isHidden in [false, true]) {
      final takenIndexes = {
        for (final addr in _addresses)
          if (addr.accountIndex == accountIndex &&
              addr.type == type &&
              addr.isLegacyDerivation == isLegacyDerivation &&
              addr.isHidden == isHidden)
            addr.index,
      };
      final count = isHidden ? defaultChangeAddressesCount : defaultReceiveAddressesCount;
      final missingIndexes = [
        for (var index = 0; index < count; index++)
          if (!takenIndexes.contains(index)) index,
      ];

      if (missingIndexes.isNotEmpty) {
        final newAddresses = await _createAddresses(
          missingIndexes,
          isHidden: isHidden,
          isLegacyDerivation: isLegacyDerivation,
          accountIndex: accountIndex,
          type: type,
        );
        addAddresses(newAddresses);
      }
    }
  }

  Future<List<BitcoinAddressRecord>> _createNewAddresses(
    int count, {
    int startIndex = 0,
    bool isHidden = false,
    BitcoinAddressType? type,
    bool isLegacyDerivation = false,
    int accountIndex = 0,
  }) =>
      _createAddresses(
        [for (var index = startIndex; index < startIndex + count; index++) index],
        isHidden: isHidden,
        isLegacyDerivation: isLegacyDerivation,
        accountIndex: accountIndex,
        type: type,
      );

  Future<List<BitcoinAddressRecord>> _createAddresses(
    List<int> indexes, {
    required bool isHidden,
    required bool isLegacyDerivation,
    required int accountIndex,
    BitcoinAddressType? type,
  }) async {
    final list = <BitcoinAddressRecord>[];

    for (final i in indexes) {
      final addrType = type ?? addressPageType;

      try {
        final hd = _hdForAddressGeneration(
          isHidden: isHidden,
          type: addrType,
          isLegacyDerivation: isLegacyDerivation,
          accountIndex: accountIndex,
        );

        final address = BitcoinAddressRecord(
          await getAddressAsync(index: i, hd: hd, addressType: addrType),
          index: i,
          isHidden: isHidden,
          isHiddenChecked: true,
          isDerivationChecked: true,
          isLegacyDerivation: isLegacyDerivation,
          type: addrType,
          network: network,
          accountIndex: accountIndex,
        );
        list.add(address);
      } on UnsupportedAddressTypeForAccountException catch (e) {
        printV("_createNewAddresses: skipping index $i, type $addrType, "
            "account $accountIndex: $e");
        return [];
      }
    }

    return list;
  }

  @action
  void addAddresses(Iterable<BitcoinAddressRecord> addresses) {
    final addressesSet = this._addresses.toSet();
    addressesSet.addAll(addresses);
    this._addresses.clear();
    this._addresses.addAll(addressesSet);
    updateAddressesByMatch();
    updateReceiveAddresses();
    updateChangeAddresses();
  }

  @action
  void addSilentAddresses(Iterable<BitcoinSilentPaymentAddressRecord> addresses) {
    final addressesSet = this.silentAddresses.toSet();
    addressesSet.addAll(addresses);
    this.silentAddresses.clear();
    this.silentAddresses.addAll(addressesSet);
    updateAddressesByMatch();
  }

  @action
  void addMwebAddresses(Iterable<BitcoinAddressRecord> addresses) {
    final addressesSet = this.mwebAddresses.toSet();
    addressesSet.addAll(addresses);
    this.mwebAddresses.clear();
    this.mwebAddresses.addAll(addressesSet);
    updateAddressesByMatch();
  }

  static const _validationTimeSlice = Duration(milliseconds: 16);

  Future<void> _validateAddresses() => _forEachTimeSliced(_addresses.toList(), _validateAddress);

  /// Before v6.1.0 every address came from the wallet's own derivation path, and P2WPKH and P2WSH
  /// records without a label load as standard ones. On a wallet whose path isn't the standard one,
  /// those are signed with the wrong key until they are relabelled as legacy.
  Future<void> _checkDerivations() {
    final unchecked = _addresses.where(
      (record) =>
          !record.isDerivationChecked &&
          !record.isLegacyDerivation &&
          record.accountIndex == 0 &&
          (record.type == SegwitAddresType.p2wpkh || record.type == SegwitAddresType.p2wsh),
    );
    return _forEachTimeSliced(unchecked.toList(), _checkDerivation);
  }

  Future<void> _forEachTimeSliced(
    List<BitcoinAddressRecord> records,
    Future<void> Function(BitcoinAddressRecord) action,
  ) async {
    final slice = Stopwatch()..start();

    for (final element in records) {
      try {
        await action(element);
      } catch (e, s) {
        Zone.current.handleUncaughtError(e, s);
      }

      if (slice.elapsed >= _validationTimeSlice) {
        await Future<void>.delayed(Duration.zero);
        slice.reset();
      }
    }
  }

  Future<void> _checkDerivation(BitcoinAddressRecord record) async {
    try {
      if (!_legacyIsStandardChain(record.type, isHidden: record.isHidden, accountIndex: 0)) {
        for (final (isLegacy, isHidden) in [
          (false, record.isHidden),
          (false, !record.isHidden),
          (true, record.isHidden),
          (true, !record.isHidden),
        ]) {
          final hd = _hdForAddressGeneration(
            isHidden: isHidden,
            type: record.type,
            isLegacyDerivation: isLegacy,
          );
          final address =
              await getAddressAsync(index: record.index, hd: hd, addressType: record.type);
          if (address == record.address) {
            record.isLegacyDerivation = isLegacy;
            record.isHidden = isHidden;
            record.isHiddenChecked = true;
            break;
          }
        }
      }
      record.isDerivationChecked = true;
    } on UnsupportedAddressTypeForAccountException catch (e) {
      printV("_checkDerivation: skipping ${record.address}: $e");
    }
  }

  Future<void> _validateAddress(BitcoinAddressRecord element) async {
    if (element.isHiddenChecked) return;

    if (element.type == SegwitAddresType.mweb) {
      // this would add a ton of startup lag for mweb addresses since we have 1000 of them
      return;
    }

    try {
      // Relabel only when the address re-derives from the other chain. A record from a path these
      // keys don't produce matches neither chain, so it keeps its label instead of flipping.
      final otherChainHd = _hdForAddressGeneration(
        isHidden: !element.isHidden,
        type: element.type,
        isLegacyDerivation: element.isLegacyDerivation,
        accountIndex: element.accountIndex,
      );
      final otherChainAddress =
          await getAddressAsync(index: element.index, hd: otherChainHd, addressType: element.type);
      if (element.address == otherChainAddress) {
        element.isHidden = !element.isHidden;
      }
      element.isHiddenChecked = true;
    } on UnsupportedAddressTypeForAccountException catch (e) {
      printV("_validateAddresses: skipping ${element.address}: $e");
    }
  }

  @override
  String get addressForBuy => super.addressForBuy;

  @action
  Future<void> setAddressType(BitcoinAddressType type) async {

    final needsAccountScopedHd =
        type is! LightningAddressType && type != SilentPaymentsAddresType.p2sp;

    BitcoinAddressType resolvedType = type;
    if (needsAccountScopedHd && !_isAddressTypeSupportedForAccount(type, currentAccountIndex)) {
      resolvedType = EXTRA_ACCOUNT_ADDRESS_TYPES.first;
    }

    _addressPageType = resolvedType;
    updateAddressesByMatch();
    walletInfo.addressPageType = addressPageType.toString();
    await walletInfo.save();
  }

  bool _isAddressPageTypeMatch(BitcoinAddressRecord addressRecord) {
    return _isAddressByType(addressRecord, addressPageType);
  }

  bool _isAddressByType(BitcoinAddressRecord addr, BitcoinAddressType type) => addr.type == type;

  bool _isUnusedReceiveAddressByType(
    BitcoinAddressRecord addressRecord,
    BitcoinAddressType type,
  ) {
    return _isCurrentAccountAddress(addressRecord) &&
        !addressRecord.isHidden &&
        !addressRecord.isUsed &&
        addressRecord.type == type;
  }

  @action
  void deleteSilentPaymentAddress(String address) {
    final addressRecord = silentAddresses.firstWhere((addressRecord) =>
        addressRecord.type == SilentPaymentsAddresType.p2sp && addressRecord.address == address);

    silentAddresses.remove(addressRecord);
    updateAddressesByMatch();
  }

  // Remove all addresses associated with a specific account index.
  @action
  Future<void> removeAddressesForAccount(int accountIndex) async {
    _addresses.removeWhere((addr) => addr.accountIndex == accountIndex);
    updateAddressesByMatch();
    updateReceiveAddresses();
    updateChangeAddresses();
    await updateAddressesInBox();
  }


  bool _isAddressTypeSupportedForAccount(BitcoinAddressType type, int accountIndex) =>
      accounts[accountIndex]?.supportedTypes.contains(type) ?? false;

  BitcoinAddressType _resolveInitialAddressPageType(BitcoinAddressType? initialAddressPageType) {

    final resolved = initialAddressPageType ??
        (walletInfo.addressPageType != null
            ? walletInfo.addressPageType == LightningAddressType.p2l.value
                ? LightningAddressType.p2l
                : BitcoinAddressType.fromValue(walletInfo.addressPageType!)
            : SegwitAddresType.p2wpkh);

    if (resolved is LightningAddressType || resolved == SilentPaymentsAddresType.p2sp) {
      return resolved;
    }

    return _isAddressTypeSupportedForAccount(resolved, currentAccountIndex)
        ? resolved
        : EXTRA_ACCOUNT_ADDRESS_TYPES.first;
  }

  Bip32Slip10Secp256k1 _hdForAddressGeneration({
    required bool isHidden,
    required BitcoinAddressType type,
    required bool isLegacyDerivation,
    int accountIndex = 0,
  }) {
    final hd = accounts.hdFor(
      accountIndex: accountIndex,
      type: type,
      isChange: isHidden,
      isLegacy: isLegacyDerivation,
    );
    if (hd == null) {
      throw UnsupportedAddressTypeForAccountException(
          "No HD for account $accountIndex, type $type, legacy $isLegacyDerivation");
    }
    return hd;
  }

  /// The indexes taken on the standard [type] chain of [accountIndex]: its own records, and the
  /// legacy ones too when the legacy derivation has the same keys, since then they are the same
  /// addresses.
  Set<int> _takenStandardIndexes({
    required bool isHidden,
    required BitcoinAddressType type,
    required int accountIndex,
  }) {
    final legacyIsSameChain =
        _legacyIsStandardChain(type, isHidden: isHidden, accountIndex: accountIndex);

    return {
      for (final record in _addresses)
        if (record.isHidden == isHidden &&
            record.type == type &&
            (walletInfo.type != WalletType.bitcoin || record.accountIndex == accountIndex) &&
            (!record.isLegacyDerivation || legacyIsSameChain))
          record.index,
    };
  }

  final Map<String, bool> _legacyIsStandardChainCache = {};

  /// Whether the legacy derivation of [type] gives the same keys as the standard one, as it does
  /// for Electrum, hardware and watch-only wallets, and BIP39 ones on the standard path.
  bool _legacyIsStandardChain(
    BitcoinAddressType type, {
    required bool isHidden,
    required int accountIndex,
  }) =>
      _legacyIsStandardChainCache.putIfAbsent("$accountIndex:$type:$isHidden", () {
        try {
          final standard = _hdForAddressGeneration(
            isHidden: isHidden,
            type: type,
            isLegacyDerivation: false,
            accountIndex: accountIndex,
          );
          final legacy = _hdForAddressGeneration(
            isHidden: isHidden,
            type: type,
            isLegacyDerivation: true,
            accountIndex: accountIndex,
          );
          return standard.publicKey.toHex() == legacy.publicKey.toHex() &&
              standard.chainCode.toHex() == legacy.chainCode.toHex();
        } on UnsupportedAddressTypeForAccountException catch (_) {
          return false;
        }
      });

  bool _isOnStandardChain(BitcoinAddressRecord record) =>
      !record.isLegacyDerivation ||
      _legacyIsStandardChain(
        record.type,
        isHidden: record.isHidden,
        accountIndex: record.accountIndex,
      );

  @action
  Future<void> setLightningAddress(String walletName, {String newAddress = ""}) async {
    if (lightningWallet == null) return;

    try {
      final path = await pathForWalletDir(name: walletName, type: WalletType.bitcoin);
      final initialized = await lightningWallet!.init(path);

      if (!initialized) {
        printV("Failed to initialize the lightning wallet");
        return;
      }

      lightningAddress = await lightningWallet!.getAddress();

      late final String username;

      if (newAddress.isEmpty) {
        if (lightningAddress != null) return;

        final randomNumber = Random.secure().nextInt(9999);
        final randomName = await generateName();
        username = "${randomName.replaceAll(" ", "")}$randomNumber".toLowerCase();
      } else {
        username = newAddress;
      }

      try {
        printV(username);
        lightningAddress = await lightningWallet!.registerAddress(username);
      } catch (e) {
        printV(e);
        printV(username);
        rethrow;
      }
    } on SdkError_NetworkError catch (_) {
    } on SdkError_SparkError catch (e) {
      if (!e.field0.contains("dns") && !e.field0.contains("TimedOut")) rethrow;
    } finally {
      lightningAddress ??= lightningWallet!.cachedAddress;
    }
  }
}
