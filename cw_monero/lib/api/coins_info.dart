import 'dart:ffi';
import 'dart:isolate';

import 'package:monero/monero.dart' as monero;
import 'package:monero/src/wallet2.dart';
import 'package:mutex/mutex.dart';

Map<int, Wallet2Coins> coinsByWallet = {};
Map<int, Mutex> _coinsMutexes = {};

Future<void> refreshCoins(Wallet2Wallet w, int accountIndex) async {
  if ((_coinsMutexes[w.ffiAddress()] ??= Mutex()).isLocked) {
    return;
  }
  coinsByWallet[w.ffiAddress()] = w.coins();
  final coinsPtr = coinsByWallet[w.ffiAddress()]!.ffiAddress();
  await (_coinsMutexes[w.ffiAddress()] ??= Mutex()).acquire();
  await Isolate.run(() => monero.Coins_refresh(Pointer.fromAddress(coinsPtr)));
  (_coinsMutexes[w.ffiAddress()] ??= Mutex()).release();
}

Future<int> countOfCoins(Wallet2Wallet w) async {
  await (_coinsMutexes[w.ffiAddress()] ??= Mutex()).acquire();
  final count = coinsByWallet[w.ffiAddress()]!.count();
  (_coinsMutexes[w.ffiAddress()] ??= Mutex()).release();
  return count;
}

Future<Wallet2CoinsInfo> getCoin(Wallet2Wallet w, int index) async {
  await (_coinsMutexes[w.ffiAddress()] ??= Mutex()).acquire();
  final coin = coinsByWallet[w.ffiAddress()]!.coin(index);
  (_coinsMutexes[w.ffiAddress()] ??= Mutex()).release();
  return coin;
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
  await (_coinsMutexes[w.ffiAddress()] ??= Mutex()).acquire();
  final coinsPtr = coinsByWallet[w.ffiAddress()]!.ffiAddress();
  await Isolate.run(() => monero.Coins_setFrozen(Pointer.fromAddress(coinsPtr), index: index));
  (_coinsMutexes[w.ffiAddress()] ??= Mutex()).release();
}

Future<void> thawCoin(Wallet2Wallet w, int index) async {
  await (_coinsMutexes[w.ffiAddress()] ??= Mutex()).acquire();
  final coinsPtr = coinsByWallet[w.ffiAddress()]!.ffiAddress();
  await Isolate.run(() => monero.Coins_thaw(Pointer.fromAddress(coinsPtr), index: index));
  (_coinsMutexes[w.ffiAddress()] ??= Mutex()).release();
}
