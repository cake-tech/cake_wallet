import 'package:cw_core/pathForWallet.dart';
import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:cw_core/root_dir.dart';
import 'package:cw_core/unspent_coins_info.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_monero/api/account_list.dart' as accounts;
import 'package:cw_monero/api/wallet_manager.dart' as manager;
import 'package:cw_monero/api/wallet_group_seed.dart';
import 'package:cw_monero/monero_wallet_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:monero/src/wallet2.dart';

class _Box extends Fake implements Box<UnspentCoinsInfo> {}

class _Wallet extends Fake implements Wallet2Wallet {
  _Wallet({this.mnemonic = 'original BIP39 mnemonic', this.statusCode = 0});
  final String mnemonic;
  final int statusCode;
  @override
  String getPassword() => 'password';
  @override
  int status() => statusCode;
  @override
  String getCacheAttribute({required String key}) {
    expect(key, 'cakewallet.seed.bip39');
    return mnemonic;
  }
}

class _Manager extends Fake implements Wallet2WalletManager {
  Wallet2Wallet result = _Wallet();
  final closed = <Wallet2Wallet>[];
  int errorsRead = 0;
  @override
  String errorString() {
    errorsRead++;
    return '';
  }
  @override
  Wallet2Wallet openWallet({required String path, required String password, int networkType = 0}) {
    return result;
  }
  @override
  void closeWallet(Wallet2Wallet wallet, bool store) {
    expect(store, isFalse);
    closed.add(wallet);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Manager native;
  late MoneroWalletService service;
  late Wallet2Wallet active;
  late String path;

  setUp(() async {
    setRootDirFromEnv();
    native = _Manager();
    manager.wmPtr = native;
    active = _Wallet();
    accounts.currentWallet = active;
    path = await pathForWallet(name: 'source', type: WalletType.monero);
    service = MoneroWalletService(_Box());
  });

  tearDown(() {
    expect(accounts.currentWallet, same(active));
    manager.openedWalletsByPath.clear();
    accounts.currentWallet = null;
  });

  test('cached source yields its seed without reopening or replacing the active wallet', () async {
    final source = _Wallet();
    manager.openedWalletsByPath[path] = source;
    expect(await service.getWalletGroupSeed('source', 'password'), source.mnemonic);
    expect(native.closed, isEmpty);
    expect(manager.openedWalletsByPath[path], same(source));
    // A rejected password must also leave the cached and active handles intact.
    await expectLater(service.getWalletGroupSeed('source', 'wrong'),
        throwsA(isA<WalletOpenException>().having(
            (error) => error.toString(), 'message', sourceWalletOpenError)));
    expect(native.closed, isEmpty);
  });

  for (final source in [_Wallet(), _Wallet(mnemonic: ''), _Wallet(statusCode: 1)]) {
    test('temporary handle cleanup (status=${source.statusCode}, seed=${source.mnemonic})', () {
      native.result = source;
      if (source.statusCode == 0 && source.mnemonic.isNotEmpty) {
        expect(readTemporaryWalletGroupSeed(native, path, 'password'), source.mnemonic);
      } else {
        expect(() => readTemporaryWalletGroupSeed(native, path, 'password'),
            throwsA(isA<WalletOpenException>().having((error) => error.toString(), 'message',
                source.statusCode != 0 ? sourceWalletOpenError : 'Unable to retrieve wallet seed')));
      }
      expect(native.closed, [source]);
      expect(native.errorsRead, 1);
      expect(manager.openedWalletsByPath, isEmpty);
    });
  }

}
