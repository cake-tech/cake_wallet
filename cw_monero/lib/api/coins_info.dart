import 'dart:ffi';
import 'dart:isolate';

import 'package:cw_monero/api/wallet_manager.dart';
import "package:monero/monero.dart" as monero;
import 'package:monero/src/wallet2.dart';
import 'package:mutex/mutex.dart';

Map<int, Wallet2Coins> coinsByWallet = {};
Map<int, Mutex> _coinsMutexes = {};

Mutex coinsMutex(int address) => _coinsMutexes[address] ??= Mutex();

void forgetCoins(int address) {
  coinsByWallet.remove(address);
  _coinsMutexes.remove(address);
}

Future<void> refreshCoins(Wallet2Wallet w, int accountIndex) async {
  if (isWalletClosed(w)) {
    return;
  }
  final mutex = coinsMutex(w.ffiAddress());
  if (mutex.isLocked) {
    return;
  }
  await mutex.acquire();
  try {
    if (isWalletClosed(w)) {
      return;
    }
    final coinsPtr = (coinsByWallet[w.ffiAddress()] = w.coins()).ffiAddress();
    await Isolate.run(() => monero.Coins_refresh(Pointer.fromAddress(coinsPtr)));
  } finally {
    mutex.release();
  }
}

Future<int> countOfCoins(Wallet2Wallet w) async {
  if (isWalletClosed(w)) {
    return 0;
  }
  final mutex = coinsMutex(w.ffiAddress());
  await mutex.acquire();
  try {
    if (isWalletClosed(w)) {
      return 0;
    }
    return coinsByWallet[w.ffiAddress()]!.count();
  } finally {
    mutex.release();
  }
}

Future<Wallet2CoinsInfo> getCoin(Wallet2Wallet w, int index) async {
  ensureOpen(w);
  final mutex = coinsMutex(w.ffiAddress());
  await mutex.acquire();
  try {
    ensureOpen(w);
    return coinsByWallet[w.ffiAddress()]!.coin(index);
  } finally {
    mutex.release();
  }
}

Future<int?> getCoinByKeyImage(Wallet2Wallet w, String keyImage) async {
  final count = await countOfCoins(w);
  for (int i = 0; i < count; i++) {
    final coin = await getCoin(w, i);
    if (keyImage == coin.keyImage()) {
      return i;
    }
  }
  return null;
}

Future<void> freezeCoin(Wallet2Wallet w, int index) async {
  if (isWalletClosed(w)) {
    return;
  }
  final mutex = coinsMutex(w.ffiAddress());
  await mutex.acquire();
  try {
    if (isWalletClosed(w)) {
      return;
    }
    final coinsPtr = coinsByWallet[w.ffiAddress()]!.ffiAddress();
    await Isolate.run(() => monero.Coins_setFrozen(Pointer.fromAddress(coinsPtr), index: index));
  } finally {
    mutex.release();
  }
}

Future<void> thawCoin(Wallet2Wallet w, int index) async {
  if (isWalletClosed(w)) {
    return;
  }
  final mutex = coinsMutex(w.ffiAddress());
  await mutex.acquire();
  try {
    if (isWalletClosed(w)) {
      return;
    }
    final coinsPtr = coinsByWallet[w.ffiAddress()]!.ffiAddress();
    await Isolate.run(() => monero.Coins_thaw(Pointer.fromAddress(coinsPtr), index: index));
  } finally {
    mutex.release();
  }
}
