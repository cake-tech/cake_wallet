import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:monero/src/wallet2.dart';

const sourceWalletOpenError = 'Unable to open source wallet. Please check your password.';

/// Read only the shared BIP39 mnemonic, never the derived legacy seed.
String readWalletGroupSeed(Wallet2Wallet wallet) {
  if (wallet.status() != 0) throw WalletOpenException(sourceWalletOpenError);
  final seed = wallet.getCacheAttribute(key: 'cakewallet.seed.bip39');
  if (seed.trim().isEmpty) throw WalletOpenException('Unable to retrieve wallet seed');
  return seed;
}

/// Called on a worker isolate. Never registers this handle as the active wallet.
String readTemporaryWalletGroupSeed(Wallet2WalletManager manager, String path, String password) {
  final wallet = manager.openWallet(path: path, password: password);
  try {
    return readWalletGroupSeed(wallet);
  } finally {
    try {
      manager.closeWallet(wallet, false);
    } finally {
      // Match the other native close paths: consume any leftover manager error.
      manager.errorString();
    }
  }
}
