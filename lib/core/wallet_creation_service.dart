import "dart:io";

import "package:cake_wallet/core/generate_wallet_password.dart";
import "package:cake_wallet/core/key_service.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/hash_wallet_identifier.dart";
import "package:cake_wallet/entities/preferences_key.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/multisig/multisig_wallet_service.dart";
import "package:cw_core/pathForWallet.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_credentials.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_service.dart";
import "package:cw_core/wallet_type.dart";
import "package:shared_preferences/shared_preferences.dart";

class WalletCreationService {
  WalletCreationService({
    required WalletType initialType,
    required this.keyService,
    required this.sharedPreferences,
    required this.settingsStore,
  }) : type = initialType {
    changeWalletType(type: type);
  }

  WalletType type;
  final SharedPreferences sharedPreferences;
  final SettingsStore settingsStore;
  final KeyService keyService;
  WalletService? _service;

  static const _isNewMoneroWalletPasswordUpdated = true;

  void changeWalletType({required WalletType type}) {
    this.type = type;
    _service = getIt.get<WalletService>(param1: type);
  }

  Future<bool> exists(String name) async {
    final walletName = name.toLowerCase();
    return (await WalletInfo.getAll())
        .any((walletInfo) => walletInfo.name.toLowerCase() == walletName);
  }

  Future<bool> typeExists(WalletType type) async =>
      (await WalletInfo.getAll()).any((walletInfo) => walletInfo.type == type);

  Future<void> checkIfExists(String name) async {
    if (await exists(name)) {
      throw WalletCreationException("Wallet with name ${name} already exists!");
    }
  }

  Future<WalletBase> create(WalletCredentials credentials, {bool? isTestnet}) async {
    await checkIfExists(credentials.name);

    credentials.password ??= generateWalletPassword();
    await keyService.saveWalletPassword(
        password: credentials.password!, walletName: credentials.name);

    if (_hasSeedPhraseLengthOption) {
      credentials.seedPhraseLength = settingsStore.seedPhraseLength.value;
    }
    final wallet = await _service!.create(credentials, isTestnet: isTestnet);

    if (wallet.type == WalletType.monero) {
      await sharedPreferences.setBool(
          PreferencesKey.moneroWalletUpdateV1Key(wallet.name), _isNewMoneroWalletPasswordUpdated);
    }

    return wallet;
  }

  bool get _hasSeedPhraseLengthOption {
    switch (type) {
      case WalletType.bitcoin:
      case WalletType.litecoin:
      case WalletType.bitcoinCash:
      case WalletType.ethereum:
      case WalletType.polygon:
      case WalletType.base:
      case WalletType.arbitrum:
      case WalletType.bsc:
      case WalletType.robinhood:
      case WalletType.solana:
      case WalletType.tron:
      case WalletType.dogecoin:
      case WalletType.nano:
      case WalletType.zcash:
      case WalletType.zano:
      case WalletType.decred:
        return true;
      case WalletType.monero:
      case WalletType.wownero:
      case WalletType.none:
      case WalletType.haven:
      case WalletType.banano:
        return false;
    }
  }

  Future<WalletBase> restoreFromKeys(WalletCredentials credentials, {bool? isTestnet}) async {
    await checkIfExists(credentials.name);

    credentials.password ??= generateWalletPassword();
    await keyService.saveWalletPassword(
        password: credentials.password!, walletName: credentials.name);

    final wallet = await _service!.restoreFromKeys(credentials, isTestnet: isTestnet);

    if (wallet.type == WalletType.monero) {
      await sharedPreferences.setBool(
          PreferencesKey.moneroWalletUpdateV1Key(wallet.name), _isNewMoneroWalletPasswordUpdated);
    }

    return wallet;
  }

  Future<WalletBase> restoreFromSeed(WalletCredentials credentials, {bool? isTestnet}) async {
    await checkIfExists(credentials.name);

    credentials.password ??= generateWalletPassword();
    await keyService.saveWalletPassword(
        password: credentials.password!, walletName: credentials.name);

    final wallet = await _service!.restoreFromSeed(credentials, isTestnet: isTestnet);

    if (wallet.type == WalletType.monero) {
      await sharedPreferences.setBool(
          PreferencesKey.moneroWalletUpdateV1Key(wallet.name), _isNewMoneroWalletPasswordUpdated);
    }

    return wallet;
  }

  Future<WalletBase> restoreFromHardwareWallet(WalletCredentials credentials) async {
    await checkIfExists(credentials.name);
    final password = generateWalletPassword();
    credentials.password = password;
    await keyService.saveWalletPassword(password: password, walletName: credentials.name);
    final wallet = await _service!.restoreFromHardwareWallet(credentials);

    if (wallet.type == WalletType.monero) {
      await sharedPreferences.setBool(
          PreferencesKey.moneroWalletUpdateV1Key(wallet.name), _isNewMoneroWalletPasswordUpdated);
    }

    return wallet;
  }

  Future<WalletBase> restoreMultiSigWallet(MutiSigWalletCredentials credentials) async {
    if (_service case final MultisigWalletService service) {
      await checkIfExists(credentials.name);

      credentials.password ??= generateWalletPassword();
      await keyService.saveWalletPassword(
        password: credentials.password!,
        walletName: credentials.name,
      );

      final dirPath = await pathForWalletDir(name:  credentials.name, type: type);
      final path = await pathForWallet(name:  credentials.name, type: type);

      credentials.derivationInfo = DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: "m/48'/0'/0'/2'",
        description: "Default Multisig",
        scriptType: "p2wpkh",
      );

      final diId = await credentials.derivationInfo!.save();

      credentials.walletInfo = WalletInfo.external(
        id: WalletBase.idFor(credentials.name, type),
        name: credentials.name,
        type: type,
        isRecovery: true,
        restoreHeight: credentials.height ?? 0,
        date: DateTime.now(),
        path: path,
        dirPath: dirPath,
        address: '',
        showIntroCakePayCard: !await typeExists(type),
        derivationInfoId: diId,
        hardwareWalletType: credentials.hardwareWalletType,
      );

      try {
        final wallet = await service.restoreMultiSigWallet(credentials);

        credentials.walletInfo!.isNonSeedWallet = true;
        credentials.walletInfo!.hashedWalletIdentifier = createHashedWalletIdentifier(wallet);
        credentials.walletInfo!.address = wallet.walletAddresses.address;
        await credentials.walletInfo!.save();
        await wallet.save();

        return wallet;
      } catch (_) {
        await removeWalletInfoOfEmptyWalletDir(credentials.walletInfo!, dirPath);
        rethrow;
      }
    }

    throw UnimplementedError("Multisig wallet creation is not supported for ${type}");
  }

  /// A failed [process] can leave the WalletInfo row that the wallet's `init()` saved
  /// without any wallet file on disk, so the wallet shows up in the list but can never be
  /// opened. Drop that row when nothing was written to [dirPath]. Anything in the directory
  /// means the coin got as far as writing its files, and then the row is kept as before.
  Future<void> removeWalletInfoOfEmptyWalletDir(WalletInfo walletInfo, String dirPath) async {
    try {
      final dir = Directory(dirPath);
      if (dir.existsSync() && dir.listSync().isNotEmpty) {
        return;
      }

      await WalletInfo.delete(walletInfo);
    } catch (e) {
      printV("Failed to remove the WalletInfo of the failed wallet creation: $e");
    }
  }
}
