import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math';

import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_monero/api/account_list.dart';
import "package:cw_monero/api/coins_info.dart";
import "package:cw_monero/api/subaddress_list.dart";
import "package:cw_monero/api/transaction_history.dart";
import "package:cw_monero/monero_account_list.dart";
import "package:monero/src/wallet2.dart";
import 'package:cw_monero/api/exceptions/setup_wallet_exception.dart';
import 'package:cw_monero/api/get_all_unspent.dart';
import 'package:cw_monero/api/wallet_manager.dart';
import "package:cw_monero/exceptions/monero_exceptions.dart";
import 'package:monero/monero.dart' as monero;
import 'package:mutex/mutex.dart';
import 'package:polyseed/polyseed.dart';

bool debugMonero = false;

int getSyncingHeight(Wallet2Wallet w) {
  // final height = monero.MONERO_cw_WalletListener_height(getWlptr());
  final h2 = ensureOpen(w).blockChainHeight();
  // printV("height: $height / $h2");
  return h2;
}

bool isNeededToRefresh(Wallet2Wallet w) {
  final wl = getWlptr(w);
  if (wl == null) return false;
  final ret = wl.isNeedToRefresh();
  wl.resetNeedToRefresh();
  return ret;
}

bool isNewTransactionExist(Wallet2Wallet w) {
  final wlptr = getWlptr(w);
  if (wlptr == null) return false;
  final ret = wlptr.isNewTransactionExist();
  wlptr.resetIsNewTransactionExist();
  return ret;
}

String getFilename(Wallet2Wallet w) => ensureOpen(w).filename();

String getSeed(Wallet2Wallet w) {
  // monero.Wallet_setCacheAttribute(wptr!, key: "cakewallet.seed", value: seed);
  final cakepolyseed = ensureOpen(w).getCacheAttribute(key: "cakewallet.seed");
  final cakepassphrase = getPassphrase(w);

  final weirdPolyseed = w.getPolyseed(passphrase: cakepassphrase);
  if (weirdPolyseed != "") return weirdPolyseed;

  if (cakepolyseed != "") {
    if (cakepassphrase != "") {
      try {
        final lang = PolyseedLang.getByPhrase(cakepolyseed);
        final coin = PolyseedCoin.POLYSEED_MONERO;
        final ps = Polyseed.decode(cakepolyseed, lang, coin);
        if (ps.isEncrypted || cakepassphrase == "") return ps.encode(lang, coin);
        ps.crypt(cakepassphrase);
        return ps.encode(lang, coin);
      } catch (e) {
        printV(e);
      }
    }
    return cakepolyseed;
  }

  final bip39 = w.getCacheAttribute(key: "cakewallet.seed.bip39");

  if (bip39.isNotEmpty) return bip39;

  final legacy = getSeedLegacy(w, null);
  return legacy;
}

String? getSeedLanguage(String? language) {
  switch (language) {
    case "Chinese (Traditional)":
      language = "Chinese (simplified)";
      break;
    case "Chinese (Simplified)":
      language = "Chinese (simplified)";
      break;
    case "Korean":
      language = "English";
      break;
    case "Czech":
      language = "English";
      break;
    case "Japanese":
      language = "English";
      break;
  }
  return language;
}

String getSeedLegacy(Wallet2Wallet w, String? language) {
  ensureOpen(w);
  final cakepassphrase = getPassphrase(w);
  language = getSeedLanguage(language);
  var legacy = w.seed(seedOffset: cakepassphrase);
  if (w.status() != 0) {
    if (w.errorString().contains("seed_language")) {
      w.setSeedLanguage(language: "English");
      legacy = w.seed(seedOffset: cakepassphrase);
    }
  }

  if (language != null) {
    w.setSeedLanguage(language: language);
    final status = w.status();
    if (status != 0) {
      final err = w.errorString();
      if (legacy.isNotEmpty) {
        return "$err\n\n$legacy";
      }
      return err;
    }
    legacy = w.seed(seedOffset: cakepassphrase);
  }

  if (w.status() != 0) {
    final err = w.errorString();
    if (legacy.isNotEmpty) {
      return "$err\n\n$legacy";
    }
    return err;
  }
  return legacy;
}

String getPassphrase(Wallet2Wallet w) => ensureOpen(w).getCacheAttribute(key: "cakewallet.passphrase");

Map<int, Map<int, Map<int, String>>> addressCache = {};

void forgetWallet(int address) {
  addressCache.remove(address);
  _lastStoreHeights.remove(address);
  _storeMutexes.remove(address);
  _nodeHeights.remove(address);
  releaseWalletListener(address);
  forgetTransactions(address);
  forgetCoins(address);
  forgetSubaddresses(address);
  MoneroAccountListBase.cachedAccounts.remove(address);
}

String getAddress(Wallet2Wallet w, {int accountIndex = 0, int addressIndex = 0}) {
  ensureOpen(w);
  addressCache[w.ffiAddress()] ??= {};
  addressCache[w.ffiAddress()]![accountIndex] ??= {};
  final cached = addressCache[w.ffiAddress()]![accountIndex]![addressIndex];
  if (cached != null) return cached;

  // this could be a while loop, but I'm in favor of making it if to not cause freezes
  if (w.numSubaddresses(accountIndex: accountIndex) - 1 < addressIndex) {
    if (w.numSubaddressAccounts() < accountIndex) {
      w.addSubaddressAccount();
    } else {
      w.addSubaddress(accountIndex: accountIndex);
    }
  }
  addressCache[w.ffiAddress()]![accountIndex]![addressIndex] ??=
      w.address(accountIndex: accountIndex, addressIndex: addressIndex);
  return addressCache[w.ffiAddress()]![accountIndex]![addressIndex]!;
}

Money getFullBalance(Wallet2Wallet w, {int accountIndex = 0}) =>
    Money.fromInt(ensureOpen(w).balance(accountIndex: accountIndex), CryptoCurrency.xmr);

Money getUnlockedBalance(Wallet2Wallet w, {int accountIndex = 0}) => Money.fromInt(
    ensureOpen(w).unlockedBalance(accountIndex: accountIndex), CryptoCurrency.xmr);

int getCurrentHeight(Wallet2Wallet w) => ensureOpen(w).blockChainHeight();

Map<int, int> _nodeHeights = {};
Map<int, Future<int>> _nodeHeightsInFlight = {};

Future<int> _refreshNodeHeight(Wallet2Wallet w) {
  if (isWalletClosed(w)) return Future.value(0);
  final inFlight = _nodeHeightsInFlight[w.ffiAddress()];
  if (inFlight != null) return inFlight;

  try {
    final wptrAddress = w.ffiAddress();
    final f = Isolate.run(() => monero.Wallet_daemonBlockChainHeight(Pointer.fromAddress(wptrAddress))).then((h) {
      _nodeHeights[wptrAddress] = h;
      return h;
    }).catchError((_) => _nodeHeights[wptrAddress] ?? 0).whenComplete(() {
      _nodeHeightsInFlight.remove(wptrAddress);
    });
    _nodeHeightsInFlight[wptrAddress] = f;
    return f;
  } catch (e) {
    printV("error refreshing node height: $e");
    _nodeHeightsInFlight.remove(w.ffiAddress());
    return Future.value(_nodeHeights[w.ffiAddress()] ?? 0);
  }
}

int getNodeHeightSync(Wallet2Wallet w) {
  if (isWalletClosed(w)) return 0;
  if (!_nodeHeightsInFlight.containsKey(w.ffiAddress())) {
    if ((_nodeHeights[w.ffiAddress()] ?? 0) != 0 && getWlptr(w)?.height() == 1) {
      return _nodeHeights[w.ffiAddress()]!;
    }
    unawaited(_refreshNodeHeight(w));
  }
  return _nodeHeights[w.ffiAddress()] ?? 0;
}

Future<bool> isConnected(Wallet2Wallet w) async {
  final wptrAddress = ensureOpen(w).ffiAddress();
  return await Isolate.run(() => monero.Wallet_connected(Pointer.fromAddress(wptrAddress))) == 1;
}

Future<bool> setupNodeSync(
    Wallet2Wallet w,
    {required String address,
    String? login,
    String? password,
    bool useSSL = false,
    bool isLightWallet = false,
    String? socksProxyAddress}) async {
  printV("""
{
  wptr: ${w.ffiAddress()},
  daemonAddress: $address,
  useSsl: $useSSL,
  proxyAddress: $socksProxyAddress ?? '',
  daemonUsername: $login ?? '',
  daemonPassword: $password ?? ''
}
""");
  final addr = ensureOpen(w).ffiAddress();
  printV("init: start");
  await Isolate.run(() {
    monero.Wallet_init(Pointer.fromAddress(addr),
        daemonAddress: address,
        useSsl: useSSL,
        proxyAddress: socksProxyAddress ?? '',
        daemonUsername: login ?? '',
        daemonPassword: password ?? '');
  });
  printV("init: end");
  ensureOpen(w);

  final status = w.status();

  if (status != 0) {
    final error = w.errorString();
    if (error != "no tx keys found for this txid") {
      printV("error: $error");
      throw SetupWalletException(message: error);
    }
  }

  if (true) {
    w.init3(
      argv0: '',
      defaultLogBaseName: 'moneroc',
      console: true,
      logPath: '',
    );
  }

  return status == 0;
}

void startRefreshSync(Wallet2Wallet w) {
  ensureOpen(w).startRefresh();
}

void setRefreshFromBlockHeight(Wallet2Wallet w, {required int height}) {
  ensureOpen(w).setRefreshFromBlockHeight(refresh_from_block_height: height);
}

void setRecoveringFromSeed(Wallet2Wallet w, {required bool isRecovery}) {
  ensureOpen(w).setRecoveringFromSeed(recoveringFromSeed: isRecovery);
  w.store();
}

// final storeMutex = Mutex();

Map<int, Mutex> _storeMutexes = {};

void refresh(Wallet2Wallet w) {
  ensureOpen(w).refresh();
}

Map<int, int> _lastStoreHeights = {};
Future<void> storeSync(Wallet2Wallet w, {bool force = false}) async {
  if (isWalletClosed(w)) return;
  final addr = w.ffiAddress();
  final mutex = _storeMutexes[addr] ??= Mutex();
  await mutex.acquire();
  try {
    if (isWalletClosed(w)) return;
    final synchronized = await Isolate.run(() => monero.Wallet_synchronized(Pointer.fromAddress(addr)));
    if (isWalletClosed(w)) return;
    final lastStoreHeight = _lastStoreHeights[addr];
    if (lastStoreHeight != null &&
        lastStoreHeight + 75000 > w.blockChainHeight() &&
        !synchronized &&
        !force) {
      return;
    }
    _lastStoreHeights[addr] = w.blockChainHeight();
    await Isolate.run(() => monero.Wallet_store(Pointer.fromAddress(addr)));
  } finally {
    mutex.release();
  }
}

Future<void> closeWalletSync(String path) async {
  final w = openedWalletsByPath.remove(path);
  if (w == null) return;
  final wmaddr = wmPtr.ffiAddress();
  final waddr = w.ffiAddress();
  final mutexes = [_storeMutexes[waddr] ??= Mutex(), txHistoryMutex(waddr), coinsMutex(waddr)];
  for (final mutex in mutexes) {
    await mutex.acquire();
  }
  try {
    await _nodeHeightsInFlight[waddr];
    await Isolate.run(() {
      monero.Wallet_pauseRefresh(Pointer.fromAddress(waddr));
      monero.Wallet_store(Pointer.fromAddress(waddr));
      monero.WalletManager_closeWallet(
          Pointer.fromAddress(wmaddr), Pointer.fromAddress(waddr), true);
      monero.WalletManager_errorString(Pointer.fromAddress(wmaddr));
    });
    forgetWallet(waddr);
  } finally {
    for (final mutex in mutexes) {
      mutex.release();
    }
  }
}

void setPasswordSync(Wallet2Wallet w, String password) {
  ensureOpen(w).setPassword(password: password);

  final status = w.status();
  if (status != 0) {
    throw MoneroWalletException(w.errorString());
  }
}


String getSecretViewKey(Wallet2Wallet w) => ensureOpen(w).secretViewKey();

String getPublicViewKey(Wallet2Wallet w) => ensureOpen(w).publicViewKey();

String getSecretSpendKey(Wallet2Wallet w) => ensureOpen(w).secretSpendKey();

String getPublicSpendKey(Wallet2Wallet w) => ensureOpen(w).publicSpendKey();

class SyncListener {
  SyncListener(this.w, this.onNewBlock, this.onNewTransaction)
      : _cachedBlockchainHeight = 0,
        _lastKnownBlockHeight = 0,
        _initialSyncHeight = 0 {
    _start();
  }

  void Function(int, int, double) onNewBlock;
  void Function() onNewTransaction;

  Timer? _updateSyncInfoTimer;
  Wallet2Wallet w;
  int _cachedBlockchainHeight;
  int _lastKnownBlockHeight;
  int _initialSyncHeight;
  int _lastKnownNodeHeight = 0;
  int _ticksSinceEmit = 0;
  static const int _heartbeatTicks = 5;

  Future<int> getNodeHeightOrUpdate(int baseHeight) async {
    if (_cachedBlockchainHeight < baseHeight || _cachedBlockchainHeight == 0) {
      _cachedBlockchainHeight = await getNodeHeight(w);
    }

    return _cachedBlockchainHeight;
  }

  void _start() {
    _cachedBlockchainHeight = 0;
    _lastKnownBlockHeight = 0;
    _lastKnownNodeHeight = 0;
    _ticksSinceEmit = 0;
    _initialSyncHeight = 0;
    _updateSyncInfoTimer ??= Timer.periodic(Duration(milliseconds: 1200), (_) async {
      if (isWalletClosed(w)) return stop();
      if (isNewTransactionExist(w)) {
        onNewTransaction();
      }

      var syncHeight = getSyncingHeight(w);

      if (syncHeight <= 0) {
        syncHeight = getCurrentHeight(w);
      }

      if (_initialSyncHeight <= 0) {
        _initialSyncHeight = syncHeight;
      }

      // in case when node didn't report new height yet
      // it is a workaround for moving height request to another isolate
      final nodeHeight = await getNodeHeightOrUpdate(syncHeight);
      if (isWalletClosed(w)) return stop();
      if (nodeHeight == 0) {
        return;
      }
      final bchHeight = max(nodeHeight, syncHeight);
      // printV("syncHeight: $syncHeight, _lastKnownBlockHeight: $_lastKnownBlockHeight, bchHeight: $bchHeight");

      _ticksSinceEmit++;
      final nothingChanged = _lastKnownBlockHeight == syncHeight &&
          _lastKnownNodeHeight == nodeHeight;
      if (nothingChanged && _ticksSinceEmit < _heartbeatTicks) {
        return;
      }
      _ticksSinceEmit = 0;

      _lastKnownBlockHeight = syncHeight;
      _lastKnownNodeHeight = nodeHeight;
      final track = bchHeight - _initialSyncHeight;
      final diff = track - (bchHeight - syncHeight);
      final ptc = diff <= 0 ? 0.0 : diff / track;
      final left = bchHeight - syncHeight;

      if ((syncHeight < 0 || left < 0)) {
        printV("not calling onNewBlock: syncHeight: $syncHeight, left: $left");
        return;
      }

      // 1. Actual new height; 2. Blocks left to finish; 3. Progress in percents;
      onNewBlock.call(syncHeight, left, ptc);
    });
  }

  void stop() => _updateSyncInfoTimer?.cancel();
}

SyncListener setListeners(Wallet2Wallet w,
    void Function(int, int, double) onNewBlock, void Function() onNewTransaction) {
  final listener = SyncListener(w, onNewBlock, onNewTransaction);
  // setListenerNative();
  return listener;
}

void onStartup() {}

void _storeSync(Wallet2Wallet w, Object _) => storeSync(w);

void startRefresh(Wallet2Wallet w) => startRefreshSync(w);

Future<void> store(Wallet2Wallet w) async => _storeSync(w, 0);

Future<int> getNodeHeight(Wallet2Wallet w) async {
  final cached = getNodeHeightSync(w);
  if (cached != 0) return cached;
  return _refreshNodeHeight(w);
}

void rescanBlockchainAsync(Wallet2Wallet w) => ensureOpen(w).rescanBlockchainAsync();

String getSubaddressLabel(Wallet2Wallet w, int accountIndex, int addressIndex) {
  return ensureOpen(w).getSubaddressLabel(accountIndex: accountIndex, addressIndex: addressIndex);
}

Future setTrustedDaemon(Wallet2Wallet w, bool trusted) async => ensureOpen(w).setTrustedDaemon(arg: trusted);

Future<bool> trustedDaemon(Wallet2Wallet w) async => ensureOpen(w).trustedDaemon();

String signMessage(Wallet2Wallet w, String message, {String address = ""}) =>
    ensureOpen(w).signMessage(message: message, address: address);

bool verifyMessage(Wallet2Wallet w, String message, String address, String signature) =>
    ensureOpen(w).verifySignedMessage(message: message, address: address, signature: signature);

Map<String, List<int>> debugCallLength() => monero.debugCallLength;

Map<String, dynamic> getWalletCacheDebug(Wallet2Wallet w) {
  try {
    final jsonString =
        monero.MONERO_Wallet_serializeCacheToJson(Pointer.fromAddress(ensureOpen(w).ffiAddress()));
    final blob = json.decode(jsonString);
    blob['cake:unspent'] = getAllUnspent(w);
    return blob as Map<String, dynamic>;
  } catch (e) {
    return {
      "error": e.toString(),
    };
  }
}
