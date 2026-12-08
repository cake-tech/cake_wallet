import 'dart:io';

import 'package:bip39/bip39.dart' as bip39;
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/bitcoin_mnemonic.dart';
import 'package:cw_bitcoin/bitcoin_mnemonics_bip39.dart';
import 'package:cw_bitcoin/bitcoin_wallet.dart';
import 'package:cw_bitcoin/bitcoin_wallet_creation_credentials.dart';
import 'package:cw_bitcoin/mnemonic_is_incorrect_exception.dart';
import 'package:cw_bitcoin/multisig/multisig_wallet.dart';
import "package:cw_core/balance.dart";
import 'package:cw_core/encryption_file_utils.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/multisig/multisig_wallet_service.dart";
import 'package:cw_core/pathForWallet.dart';
import 'package:cw_core/payjoin_session.dart';
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import 'package:cw_core/unspent_coins_info.dart';
import 'package:cw_core/utils/zpub.dart';
import "package:cw_core/wallet_base.dart";
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_service.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:hive/hive.dart';

class BitcoinWalletService extends WalletService<
        BitcoinNewWalletCredentials,
        BitcoinRestoreWalletFromSeedCredentials,
        BitcoinWalletFromKeysCredentials,
        BitcoinRestoreWalletFromHardware>
    implements MultisigWalletService<BitcoinMutiSigWalletCredentials> {
  BitcoinWalletService(this.unspentCoinsInfoSource, this.payjoinSessionSource, this.isDirect);

  final Box<UnspentCoinsInfo> unspentCoinsInfoSource;
  final Box<PayjoinSession> payjoinSessionSource;
  final bool isDirect;

  @override
  WalletType getType() => WalletType.bitcoin;

  @override
  Future<BitcoinWallet> create(BitcoinNewWalletCredentials credentials, {bool? isTestnet}) async {
    final network = isTestnet == true ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
    credentials.walletInfo?.network = network.value;

    final String mnemonic;
    final derivationInfo = await credentials.walletInfo!.getDerivationInfo();
    derivationInfo.derivationType =
        credentials.derivationInfo?.derivationType ?? derivationInfo.derivationType;
    derivationInfo.derivationPath =
        credentials.derivationInfo?.derivationPath ?? derivationInfo.derivationPath;
    derivationInfo.description =
        credentials.derivationInfo?.description ?? derivationInfo.description;
    derivationInfo.scriptType = credentials.derivationInfo?.scriptType ?? derivationInfo.scriptType;
    await derivationInfo.save();
    switch (derivationInfo.derivationType) {
      case DerivationType.bip39:
        final strength = credentials.seedPhraseLength == 24 ? 256 : 128;

        mnemonic = credentials.mnemonic ?? MnemonicBip39.generate(strength: strength);
        break;
      case DerivationType.electrum:
      default:
        mnemonic = await generateElectrumMnemonic();
        break;
    }
    await derivationInfo.save();

    final wallet = await BitcoinWalletBase.create(
      mnemonic: mnemonic,
      password: credentials.password!,
      passphrase: credentials.passphrase,
      walletInfo: credentials.walletInfo!,
      unspentCoinsInfo: unspentCoinsInfoSource,
      payjoinBox: payjoinSessionSource,
      network: network,
      encryptionFileUtils: encryptionFileUtilsFor(isDirect),
    );

    await wallet.save();
    await wallet.init();

    return wallet;
  }

  @override
  Future<bool> isWalletExit(String name) async =>
      File(await pathForWallet(name: name, type: getType())).existsSync();

  @override
  Future<BitcoinWallet> openWallet(String name, String password) async {
    final walletInfo = await WalletInfo.get(name, getType());
    if (walletInfo == null) {
      throw WalletNotFoundException(name: name, type: getType());
    }
    try {
      final wallet = await _openBitcoinOrMultisigWallet(name, password, walletInfo);
      await wallet.init();
      saveBackup(name);
      return wallet;
    } catch (_) {
      await restoreWalletFilesFromBackup(name);
      final wallet = await _openBitcoinOrMultisigWallet(name, password, walletInfo);
      await wallet.init();
      return wallet;
    }
  }

  Future<BitcoinWallet> _openBitcoinOrMultisigWallet(
    String name,
    String password,
    WalletInfo walletInfo,
  ) async {
    final encryptionFileUtils = encryptionFileUtilsFor(isDirect);

    final derivationInfo = await walletInfo.getDerivationInfo();
    final isMultisigPath = BitcoinMultisigWallet.isMultisigPath(derivationInfo.derivationPath);

    if (isMultisigPath) {
      return BitcoinMultisigWallet.open(
        password: password,
        name: name,
        walletInfo: walletInfo,
        unspentCoinsInfo: unspentCoinsInfoSource,
        payjoinBox: payjoinSessionSource,
        encryptionFileUtils: encryptionFileUtils,
      );
    }

    return BitcoinWalletBase.open(
      password: password,
      name: name,
      walletInfo: walletInfo,
      unspentCoinsInfo: unspentCoinsInfoSource,
      payjoinBox: payjoinSessionSource,
      encryptionFileUtils: encryptionFileUtils,
    );
  }

  @override
  Future<void> remove(String wallet) async {
    File(await pathForWalletDir(name: wallet, type: getType())).delete(recursive: true);
    final walletInfo = await WalletInfo.get(wallet, getType());
    if (walletInfo == null) {
      throw WalletNotFoundException(name: wallet, type: getType());
    }
    await WalletInfo.delete(walletInfo);

    final unspentCoinsToDelete = unspentCoinsInfoSource.values
        .where((unspentCoin) => unspentCoin.walletId == walletInfo.id)
        .toList();

    final keysToDelete = unspentCoinsToDelete.map((unspentCoin) => unspentCoin.key).toList();

    if (keysToDelete.isNotEmpty) {
      await unspentCoinsInfoSource.deleteAll(keysToDelete);
    }
  }

  @override
  Future<BitcoinWallet> restoreFromHardwareWallet(BitcoinRestoreWalletFromHardware credentials,
      {bool? isTestnet}) async {
    final network = isTestnet == true ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
    credentials.walletInfo?.network = network.value;
    final derivationInfo = await credentials.walletInfo!.getDerivationInfo();
    derivationInfo.derivationPath = credentials.hwAccountData.derivationPath;

    final xpub = convertAnyToXpub(credentials.hwAccountData.xpub!);

    await credentials.walletInfo!.save();
    final wallet = BitcoinWallet(
      password: credentials.password!,
      xpub: xpub,
      walletInfo: credentials.walletInfo!,
      derivationInfo: derivationInfo,
      unspentCoinsInfo: unspentCoinsInfoSource,
      networkParam: network,
      encryptionFileUtils: encryptionFileUtilsFor(isDirect),
      payjoinBox: payjoinSessionSource,
      useLightning: false,
    );
    await wallet.save();
    await wallet.init();
    return wallet;
  }

  @override
  Future<BitcoinWallet> restoreFromKeys(BitcoinWalletFromKeysCredentials credentials,
      {bool? isTestnet}) async {
    final network = isTestnet == true ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
    credentials.walletInfo?.network = network.value;

    final xpub = convertAnyToXpub(credentials.xpub);

    final wallet = BitcoinWallet(
      password: credentials.password!,
      xpub: xpub,
      walletInfo: credentials.walletInfo!,
      derivationInfo: await credentials.walletInfo!.getDerivationInfo(),
      unspentCoinsInfo: unspentCoinsInfoSource,
      networkParam: network,
      encryptionFileUtils: encryptionFileUtilsFor(isDirect),
      payjoinBox: payjoinSessionSource,
      useLightning: false,
    );

    await wallet.save();
    await wallet.init();
    return wallet;
  }

  @override
  Future<BitcoinWallet> restoreFromSeed(BitcoinRestoreWalletFromSeedCredentials credentials,
      {bool? isTestnet}) async {
    if (!validateMnemonic(credentials.mnemonic) && !bip39.validateMnemonic(credentials.mnemonic)) {
      throw BitcoinMnemonicIsIncorrectException();
    }

    final network = isTestnet == true ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
    credentials.walletInfo?.network = network.value;

    final wallet = await BitcoinWalletBase.create(
      password: credentials.password!,
      passphrase: credentials.passphrase,
      mnemonic: credentials.mnemonic,
      walletInfo: credentials.walletInfo!,
      unspentCoinsInfo: unspentCoinsInfoSource,
      payjoinBox: payjoinSessionSource,
      network: network,
      encryptionFileUtils: encryptionFileUtilsFor(isDirect),
    );
    await wallet.save();
    await wallet.init();
    return wallet;
  }

  @override
  Future<WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo>>
      restoreMultiSigWallet(BitcoinMutiSigWalletCredentials credentials, {bool? isTestnet}) async {
    final network = isTestnet == true ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
    credentials.walletInfo?.network = network.value;

    final wallet = await BitcoinMultisigWallet.create(
      password: credentials.password!,
      walletInfo: credentials.walletInfo!,
      unspentCoinsInfo: unspentCoinsInfoSource,
      payjoinBox: payjoinSessionSource,
      network: network,
      encryptionFileUtils: encryptionFileUtilsFor(isDirect),
      multisigConfig: credentials.multisigConfig,
    );

    await wallet.save();
    await wallet.init();

    return wallet;
  }
}
