import "dart:io";

import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/entities/auto_generate_subaddress_status.dart";
import "package:cake_wallet/entities/priority_for_wallet_type.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/store/settings_store.dart";
import 'package:cake_wallet/utils/network_image_cache.dart';
import 'package:cake_wallet/utils/package_info.dart';
import "package:cake_wallet/view_model/hardware_wallet/trezor_connect_view_model.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:collection/collection.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pathForWallet.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:mobx/mobx.dart";

part "other_settings_view_model.g.dart";

class OtherSettingsViewModel = OtherSettingsViewModelBase with _$OtherSettingsViewModel;

abstract class OtherSettingsViewModelBase with Store {
  OtherSettingsViewModelBase(this._settingsStore, this._wallet, this.sendViewModel)
      : walletType = _wallet.type,
        chainId = _wallet.chainId,
        currentVersion = '' {
    PackageInfo.fromPlatform()
        .then((PackageInfo packageInfo) => currentVersion = packageInfo.version);
    loadImageCacheSize();

    final priority = _settingsStore.getPriority(_wallet.type, chainId: _wallet.chainId);
    final priorities = priorityForWalletType(_wallet.type);

    if (!priorities.contains(priority) && priorities.isNotEmpty) {
      _settingsStore.setPriority(_wallet.type, priorities.first, chainId: _wallet.chainId);
    }
  }

  final WalletType walletType;
  final int? chainId;
  final WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> _wallet;

  @observable
  String currentVersion;

  final SettingsStore _settingsStore;
  final SendViewModel sendViewModel;

  bool get hasSignVerify => _wallet.canSignMessages;

  @computed
  TransactionPriority get transactionPriority {
    final priority = _settingsStore.getPriority(walletType, chainId: chainId);

    if (priority == null) {
      throw BadWalletTypeException("Unexpected type ${walletType.toString()}", walletType);
    }

    return priority;
  }

  @computed
  bool get isAutoGenerateSubaddressesEnabled =>
      _settingsStore.autoGenerateSubaddressStatus != AutoGenerateSubaddressStatus.disabled;

  @action
  void setAutoGenerateSubaddresses(bool value) {
    _wallet.isEnabledAutoGenerateSubaddress = value;
    _settingsStore.autoGenerateSubaddressStatus =
        value ? AutoGenerateSubaddressStatus.enabled : AutoGenerateSubaddressStatus.disabled;
  }

  bool get isAutoGenerateSubaddressesVisible => [
        WalletType.monero,
        WalletType.wownero,
        WalletType.bitcoin,
        WalletType.litecoin,
        WalletType.bitcoinCash,
        WalletType.dogecoin,
        WalletType.decred,
      ].contains(_wallet.type);

  @computed
  bool get isMoneroWallet => _wallet.type == WalletType.monero;

  @computed
  bool get shouldSaveRecipientAddress => _settingsStore.shouldSaveRecipientAddress;

  @computed
  bool get changeRepresentativeEnabled =>
      [WalletType.nano, WalletType.banano].contains(_wallet.type);

  @computed
  bool get changeHardwareWalletTypeEnabled => [
        HardwareWalletType.cupcake,
        HardwareWalletType.coldcard,
        HardwareWalletType.seedsigner,
      ].contains(_wallet.hardwareWalletType);

  @computed
  bool get displayTransactionPriority => !(changeRepresentativeEnabled ||
      [
        WalletType.solana,
        WalletType.tron,
        WalletType.arbitrum,
        WalletType.robinhood,
      ].contains(_wallet.type));

  String localizedPriorityTitle(TransactionPriority priority) {
    switch (priority.title.toLowerCase()) {
      case 'automatic':
        return S.current.automatic;
      case 'slow':
        return S.current.transaction_priority_slow;
      case 'medium':
        return S.current.transaction_priority_medium;
      case 'fast':
        return S.current.transaction_priority_fast;
      case 'fastest':
        return S.current.transaction_priority_fastest;
      case 'custom':
        return S.current.custom;
      case 'regular':
        return S.current.transaction_priority_regular;
      default:
        return priority.title;
    }
  }

  String getDisplayPriority(dynamic priority) {
    final _priority = priority as TransactionPriority;
    final localized = localizedPriorityTitle(_priority);

    if ([
      WalletType.bitcoin,
      WalletType.litecoin,
      WalletType.bitcoinCash,
      WalletType.dogecoin,
    ].contains(_wallet.type)) {
      final rate = bitcoin!.getFeeRate(_wallet, _priority);
      final labeled = bitcoin!.bitcoinTransactionPriorityWithLabel(_priority, rate);
      return labeled.replaceFirst(_priority.title, localized);
    }

    return localized;
  }

  String getDisplayBitcoinPriority(dynamic priority, int customValue) {
    final _priority = priority as TransactionPriority;
    final localized = localizedPriorityTitle(_priority);

    if ([
      WalletType.bitcoin,
      WalletType.litecoin,
      WalletType.bitcoinCash,
      WalletType.dogecoin,
    ].contains(_wallet.type)) {
      final rate = bitcoin!.getFeeRate(_wallet, _priority);
      final labeled =
          bitcoin!.bitcoinTransactionPriorityWithLabel(_priority, rate, customRate: customValue);
      return labeled.replaceFirst(_priority.title, localized);
    }

    return localized;
  }

  void onDisplayPrioritySelected(TransactionPriority priority) =>
      _settingsStore.setPriority(walletType, priority, chainId: chainId);

  void onDisplayBitcoinPrioritySelected(TransactionPriority priority, double customValue) {
    if (_wallet.type == WalletType.bitcoin) {
      _settingsStore.customBitcoinFeeRate = customValue.round();
    }
    _settingsStore.setPriority(_wallet.type, priority, chainId: _wallet.chainId);
  }

  @action
  Future<void> onHardwareWalletTypeChanged(HardwareWalletType hwType) async {
    _wallet.walletInfo.hardwareWalletType = hwType;
    await _wallet.walletInfo.save();
  }

  @computed
  double get customBitcoinFeeRate => _settingsStore.customBitcoinFeeRate.toDouble();

  @action
  void setShouldSaveRecipientAddress(bool value) =>
      _settingsStore.shouldSaveRecipientAddress = value;

  @computed
  bool get showCiBuildOverlay => _settingsStore.showCiBuildOverlay;

  @action
  void setShowCiBuildOverlay(bool value) => _settingsStore.showCiBuildOverlay = value;

  @observable
  int? imageCacheSize;

  @computed
  String? get imageCacheSizeText =>
      imageCacheSize == null ? null : _formatByteSize(imageCacheSize!);

  @action
  Future<void> loadImageCacheSize() async =>
      imageCacheSize = await NetworkImageCache.instance.size();

  @action
  Future<void> clearImageCache() async {
    await NetworkImageCache.instance.clear();
    await loadImageCacheSize();
  }

  int? get customPriorityItemIndex {
    final priorities = priorityForWalletType(walletType);
    final customItem = priorities
        .firstWhereOrNull((element) => element == bitcoin!.getBitcoinTransactionPriorityCustom());
    return customItem != null ? priorities.indexOf(customItem) : null;
  }

  int? get maxCustomFeeRate {
    if (_wallet.type == WalletType.bitcoin) {
      return bitcoin!.getMaxCustomFeeRate(_wallet);
    }
    return null;
  }

  bool get hasPayjoin => _wallet.hasPayjoinSupport;

  bool get isTrezorWallet => _wallet.hardwareWalletType == HardwareWalletType.trezor;

  bool get hasLightning => _wallet.hasLightningSupport;

  Future<File?> getLightningLog() async {
    final path = await pathForWalletDir(name: _wallet.name, type: walletType);
    final logFile = File("$path/lightning.log");

    return logFile.existsSync() ? logFile : null;
  }

  Future<File?> getPayjoinLog() async {
    final path = await pathForWalletDir(name: _wallet.name, type: walletType);
    final logFile = File("$path/payjoin.log");

    return logFile.existsSync() ? logFile : null;
  }

  Future<File?> getTrezorLog() async {
    final logFile = File(await TrezorConnectViewModelBase.logFile);
    return logFile.existsSync() ? logFile : null;
  }

  String _formatByteSize(int bytes) {
    const units = ["B", "KB", "MB", "GB"];
    var size = bytes.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    return unit == 0 ? "$bytes B" : "${size.toStringAsFixed(1)} ${units[unit]}";
  }

}
