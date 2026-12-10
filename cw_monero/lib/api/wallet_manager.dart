import "dart:async";
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_monero/api/account_list.dart';
import 'package:cw_monero/api/exceptions/wallet_opening_exception.dart';
import 'package:cw_monero/api/exceptions/wallet_restore_from_keys_exception.dart';
import 'package:cw_monero/api/exceptions/wallet_restore_from_seed_exception.dart';
import 'package:cw_monero/api/transaction_history.dart';
import 'package:cw_monero/api/wallet.dart';
import 'package:cw_monero/ledger.dart';
import 'package:flutter/foundation.dart';
import 'package:monero/src/monero.dart';
import 'package:monero/src/wallet2.dart';
import 'package:monero/monero.dart' as monero;

class MoneroCException implements Exception {
  final String message;

  MoneroCException(this.message);

  @override
  String toString() => message;
}

void checkIfMoneroCIsFine() {
  final checksum = MoneroWalletChecksum();
  final cppCsCpp = checksum.checksum_wallet2_api_c_cpp();
  final cppCsH = checksum.checksum_wallet2_api_c_h();
  final cppCsExp = checksum.checksum_wallet2_api_c_exp();

  final dartCsCpp = monero.wallet2_api_c_cpp_sha256;
  final dartCsH = monero.wallet2_api_c_h_sha256;
  final dartCsExp = monero.wallet2_api_c_exp_sha256;

  if (cppCsCpp != dartCsCpp) {
    throw MoneroCException(
        "monero_c and monero.dart cpp wrapper code mismatch.\nLogic errors can occur.\nRefusing to run in release mode.\ncpp: '$cppCsCpp'\ndart: '$dartCsCpp'");
  }

  if (cppCsH != dartCsH) {
    throw MoneroCException(
        "monero_c and monero.dart cpp wrapper header mismatch.\nLogic errors can occur.\nRefusing to run in release mode.\ncpp: '$cppCsH'\ndart: '$dartCsH'");
  }

  if (cppCsExp != dartCsExp && (Platform.isIOS || Platform.isMacOS)) {
    throw MoneroCException(
        "monero_c and monero.dart wrapper export list mismatch.\nLogic errors can occur.\nRefusing to run in release mode.\ncpp: '$cppCsExp'\ndart: '$dartCsExp'");
  }
}

Wallet2WalletManager? _wmPtr;
Wallet2WalletManager wmPtr = (() {
  try {
    // Problems with the wallet? Crashes? Lags? this will print all calls to xmr
    // codebase, so it will be easier to debug what happens. At least easier
    // than plugging gdb in. Especially on windows/android.
    monero.printStarts = false;
    if (kDebugMode && debugMonero) {
      MoneroWalletManagerFactory().setLogLevel(4);
    }
    _wmPtr ??= MoneroWalletManagerFactory().getWalletManager();
    if (kDebugMode && debugMonero) {
      MoneroWalletManagerFactory().setLogLevel(4);
    }
    printV("ptr: $_wmPtr");
  } catch (e) {
    printV(e);
    rethrow;
  }
  return _wmPtr!;
})();

Wallet2Wallet createWalletPointer() {
  final newWptr = wmPtr.createWallet(path: "", password: "", language: "", networkType: 0);
  return newWptr;
}

Wallet2Wallet createWallet(
    {required String path,
    required String password,
    required String language,
    required String passphrase,
    int nettype = 0}) {
  language = getSeedLanguage(language)!;
  final newW =
      wmPtr.createWallet(path: path, password: password, language: language, networkType: 0);

  int status = newW.status();
  if (status != 0) {
    throw WalletCreationException(newW.errorString());
  }
  newW.store(path: path);
  setupBackgroundSync(password, newW);
  newW.store(path: path);

  newW.setCacheAttribute(key: "cakewallet.passphrase", value: passphrase);
  newW.store(path: path);
  openedWalletsByPath[path] = newW;

  return newW;
}

bool isWalletExist({required String path}) => wmPtr.walletExists(path);

Wallet2Wallet restoreWalletFromSeedSync(
    {required String path,
    required String password,
    required String passphrase,
    required String seed,
    int nettype = 0,
    int restoreHeight = 0}) {
  final newW = wmPtr.recoveryWallet(
    path: path,
    password: password,
    mnemonic: seed,
    restoreHeight: restoreHeight,
    seedOffset: passphrase,
    networkType: 0,
  );

  final status = newW.status();

  if (status != 0) {
    final error = newW.errorString();
    if (error.contains('word list failed verification')) {
      throw WalletRestoreFromSeedException(
        message:
            "Seed verification failed, please make sure you entered the correct seed with the correct words order",
      );
    }
    throw WalletRestoreFromSeedException(message: error);
  }

  setRefreshFromBlockHeight(newW, height: restoreHeight);
  setupBackgroundSync(password, newW);

  newW.setCacheAttribute(key: "cakewallet.passphrase", value: passphrase);

  openedWalletsByPath[path] = newW;

  newW.store(path: path);

  return newW;
}

void storePassphrase(Wallet2Wallet w, {required String path, required String passphrase}) {
  w.setCacheAttribute(key: "cakewallet.passphrase", value: passphrase);
  w.store(path: path);
}

Wallet2Wallet restoreWalletFromKeys(
    {required String path,
    required String password,
    required String language,
    required String address,
    required String viewKey,
    required String spendKey,
    int nettype = 0,
    int restoreHeight = 0}) {
  var newW = (spendKey != "")
      ? wmPtr.createDeterministicWalletFromSpendKey(
          path: path,
          password: password,
          language: language,
          spendKeyString: spendKey,
          newWallet: true,
          // TODO(mrcyjanek): safe to remove
          restoreHeight: restoreHeight)
      : wmPtr.createWalletFromKeys(
          path: path,
          password: password,
          restoreHeight: restoreHeight,
          addressString: address,
          viewKeyString: viewKey,
          spendKeyString: spendKey,
          nettype: 0,
        );

  int status = newW.status();
  if (status != 0) {
    throw WalletRestoreFromKeysException(message: newW.errorString());
  }
  newW.store(path: path);

  // CW-712 - Try to restore deterministic wallet first, if the view key doesn't
  // match the view key provided
  if (spendKey != "") {
    final viewKeyRestored = newW.secretViewKey();
    if (viewKey != viewKeyRestored && viewKey != "") {
      wmPtr.closeWallet(newW, false);
      File(path).deleteSync();
      File(path + ".keys").deleteSync();
      newW = wmPtr.createWalletFromKeys(
        path: path,
        password: password,
        restoreHeight: restoreHeight,
        addressString: address,
        viewKeyString: viewKey,
        spendKeyString: spendKey,
        nettype: 0,
      );
      int status = newW.status();
      if (status != 0) {
        throw WalletRestoreFromKeysException(message: newW.errorString());
      }
      newW.store(path: path);

      setupBackgroundSync(password, newW);
    }
  }


  if (restoreHeight > 0) {
    setRefreshFromBlockHeight(newW, height: restoreHeight);
    newW.store(path: path);
  }

  openedWalletsByPath[path] = newW;

  return newW;
}

// English only, because normalization.
Wallet2Wallet restoreWalletFromPolyseedWithOffset(
    {required String path,
    required String password,
    required String seed,
    required String seedOffset,
    required String language,
    int nettype = 0}) {
  final newW = wmPtr.createWalletFromPolyseed(
    path: path,
    password: password,
    networkType: nettype,
    mnemonic: seed,
    seedOffset: seedOffset,
    newWallet: true, // safe to remove
    restoreHeight: 0,
    kdfRounds: 1,
  );

  int status = newW.status();

  if (status != 0) {
    final err = newW.errorString();
    printV("err: $err");
    throw WalletRestoreFromKeysException(message: err);
  }


  newW.setCacheAttribute(key: "cakewallet.seed", value: seed);
  newW.setCacheAttribute(key: "cakewallet.passphrase", value: seedOffset);
  newW.store(path: path);

  setupBackgroundSync(password, newW);
  storeSync(newW);

  openedWalletsByPath[path] = newW;

  return newW;
}

Wallet2Wallet restoreWalletFromSpendKeySync(
    {required String path,
    required String password,
    required String seed,
    required String language,
    required String spendKey,
    int nettype = 0,
    int restoreHeight = 0}) {
  // txhistory = null;
  // wptr = monero.WalletManager_createWalletFromKeys(
  //   wmPtr,
  //   path: path,
  //   password: password,
  //   restoreHeight: restoreHeight,
  //   addressString: '',
  //   spendKeyString: spendKey,
  //   viewKeyString: '',
  //   nettype: 0,
  // );

  final newW = wmPtr.createDeterministicWalletFromSpendKey(
    path: path,
    password: password,
    language: language,
    spendKeyString: spendKey,
    newWallet: true, // TODO(mrcyjanek): safe to remove
    restoreHeight: restoreHeight,
  );

  int status = newW.status();

  if (status != 0) {
    final err = newW.errorString();
    printV("err: $err");
    throw WalletRestoreFromKeysException(message: err);
  }


  if (restoreHeight > 0) {
    setRefreshFromBlockHeight(newW, height: restoreHeight);
    newW.store(path: path);
  }
  newW.setCacheAttribute(key: "cakewallet.seed", value: seed);

  storeSync(newW);

  setupBackgroundSync(password, newW);

  openedWalletsByPath[path] = newW;

  return newW;
}

Future<Wallet2Wallet> restoreWalletFromHardwareWallet(
    {required String path,
    required String password,
    required String deviceName,
    int nettype = 0,
    int restoreHeight = 0}) async {
  final wmPtr = MoneroWalletManagerFactory().getWalletManager().ffiAddress();
  final newWptrAddr = await Isolate.run(() {
    return monero.WalletManager_createWalletFromDevice(Pointer.fromAddress(wmPtr),
            path: path, password: password, restoreHeight: restoreHeight, deviceName: deviceName)
        .address;
  });
  final newW = MoneroWallet(Pointer.fromAddress(newWptrAddr));

  final status = newW.status();

  if (status != 0) {
    final error = newW.errorString();
    throw WalletRestoreFromSeedException(message: error);
  }


  setRefreshFromBlockHeight(newW, height: restoreHeight);

  newW.store(path: path);
  openedWalletsByPath[path] = newW;

  return newW;
}

Map<String, Wallet2Wallet> openedWalletsByPath = {};

// by identity, not address: a wallet reopened at a recycled address is a new object
bool isWalletClosed(Wallet2Wallet w) => !openedWalletsByPath.values.any((o) => identical(o, w));

class WalletClosedException implements Exception {
  WalletClosedException(this.address);

  final int address;

  @override
  String toString() => "WalletClosedException: wallet 0x${address.toRadixString(16)} was closed";
}

Wallet2Wallet ensureOpen(Wallet2Wallet w) {
  if (isWalletClosed(w)) throw WalletClosedException(w.ffiAddress());
  return w;
}

Future<Wallet2Wallet> loadWallet({required String path, required String password, int nettype = 0}) async {
  if (openedWalletsByPath[path] != null) {
    return openedWalletsByPath[path]!;
  }
  // TODO(malik): save the wallet somewhere else ig
  // if (currentWallet != null) {
  //   final addr = currentWallet!.ffiAddress();
  //   unawaited(Isolate.run(() {
  //     monero.Wallet_store(Pointer.fromAddress(addr));
  //   }));
  // }

  /// Get the device type
  /// 0: Software Wallet
  /// 1: Ledger
  /// 2: Trezor
  var deviceType = 0;

  if (Platform.isAndroid || Platform.isIOS) {
    deviceType = wmPtr.queryWalletDevice(
      keysFileName: "$path.keys",
      password: password,
      kdfRounds: 1,
    );
    final status = wmPtr.errorString();
    if (status != "") {
      printV("loadWallet:" + status);
      // This is most likely closeWallet call leaking error. This is fine.
      if (status.contains("failed to save file")) {
        printV("loadWallet: error leaked: $status");
        deviceType = 0;
      } else {
        throw WalletOpeningException(message: status);
      }
    }
  } else {
    deviceType = 0;
  }

    if (deviceType == 1) {
      if (gLedger == null) {
       throw HardwareWalletNotConnectedException("Tried to open a ledger wallet with no ledger connected");
    }
    enableLedgerExchange(gLedger!);
  }

  final addr = wmPtr.ffiAddress();
  final newWptrAddr = await Isolate.run(() {
    return monero.WalletManager_openWallet(Pointer.fromAddress(addr),
            path: path, password: password)
        .address;
  });

  final newW = MoneroWallet(Pointer.fromAddress(newWptrAddr));

  int status = newW.status();
  if (status != 0) {
    final err = newW.errorString();
    printV("loadWallet:" + err);
    throw WalletOpeningException(message: err);
  }
  if (deviceType == 0) {
    setupBackgroundSync(password, newW);
  }

  openedWalletsByPath[path] = newW;

  return newW;
}

void setupBackgroundSync(String password, Wallet2Wallet wallet) {
  if (isViewOnlyBySpendKey(wallet)) {
    return;
  }
  wallet.setupBackgroundSync(
      backgroundSyncType: 2, walletPassword: password, backgroundCachePassword: '');
  if (wallet.status() != 0) {
    // We simply ignore the error.
    printV("setupBackgroundSync: ${wallet.errorString()}");
  }
}

Future<Wallet2Wallet> openWallet({required String path, required String password, int nettype = 0}) =>
    loadWallet(path: path, password: password, nettype: nettype);

bool isViewOnlyBySpendKey(Wallet2Wallet wallet) => int.tryParse(wallet.secretSpendKey()) == 0;
