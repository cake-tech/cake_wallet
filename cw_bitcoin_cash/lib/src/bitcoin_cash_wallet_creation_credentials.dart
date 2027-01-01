import 'package:cw_core/wallet_credentials.dart';
import 'package:cw_core/wallet_info.dart';

class BitcoinCashNewWalletCredentials extends WalletCredentials {
  BitcoinCashNewWalletCredentials({
    required String name,
    WalletInfo? walletInfo,
    String? password,
    String? passphrase,
    this.mnemonic,
  }) : super(
          name: name,
          walletInfo: walletInfo,
          password: password,
          passphrase: passphrase,
        );
  final String? mnemonic;
}

class BitcoinCashRestoreWalletFromSeedCredentials extends WalletCredentials {
  BitcoinCashRestoreWalletFromSeedCredentials({
    required String name,
    required String password,
    required this.mnemonic,
    WalletInfo? walletInfo,
    String? passphrase,
  }) : super(name: name, password: password, walletInfo: walletInfo, passphrase: passphrase);

  final String mnemonic;
}

class BitcoinCashWalletFromKeysCredentials extends WalletCredentials {
  BitcoinCashWalletFromKeysCredentials({
    required String name,
    required String password,
    required this.xpub,
    WalletInfo? walletInfo,
    super.hardwareWalletType,
  }) : super(name: name, password: password, walletInfo: walletInfo);

  final String xpub;
}
