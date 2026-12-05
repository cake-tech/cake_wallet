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
  int opens = 0;
  final closed = <Wallet2Wallet>[];
  int errorsRead = 0;
  @override
  String errorString() {
    errorsRead++;
    return '';
  }
  @override
  Wallet2Wallet openWallet({required String path, required String password, int networkType = 0}) {
    opens++;
    return result;
  }
  @override
  void closeWallet(Wallet2Wallet wallet, bool store) {
    expect(store, isFalse);
    closed.add(wallet);
  }
}

class _MigrationService extends MoneroWalletService {
  _MigrationService(this.events) : super(_Box());
  final List<String> events;
  @override
  Future<void> repairOldAndroidWallet(String name) async {
    events.add('repair:$name');
  }
}

class _MigrationManager extends _Manager {
  _MigrationManager(this.events);
  final List<String> events;
  @override
  int ffiAddress() {
    events.add('native open');
    throw StateError('Stop before native open in this unit test');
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
    manager.openedWalletsByPath.clear();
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
    expect(native.opens, 0);
    expect(native.closed, isEmpty);
    expect(manager.openedWalletsByPath[path], same(source));
  });

  test('cached source rejects a wrong password without opening or closing anything', () async {
    manager.openedWalletsByPath[path] = _Wallet();
    await expectLater(service.getWalletGroupSeed('source', 'wrong'),
        throwsA(isA<WalletOpenException>().having(
            (error) => error.toString(), 'message', sourceWalletOpenError)));
    expect(native.opens, 0);
    expect(native.closed, isEmpty);
  });

  test('uncached source is closed without saving and never registered as active', () async {
    expect(readTemporaryWalletGroupSeed(native, path, 'password'), 'original BIP39 mnemonic');
    expect(native.opens, 1);
    expect(native.closed, [native.result]);
    expect(native.errorsRead, 1);
    expect(manager.openedWalletsByPath, isEmpty);
  });

  for (final failed in [_Wallet(mnemonic: ''), _Wallet(statusCode: 1)]) {
    test('temporary handle is closed on a seed read failure', () async {
      native.result = failed;
      expect(() => readTemporaryWalletGroupSeed(native, path, 'password'),
          throwsA(isA<WalletOpenException>().having((error) => error.toString(), 'message',
              failed.statusCode != 0 ? sourceWalletOpenError : 'Unable to retrieve wallet seed')));
      expect(native.closed, [failed]);
      expect(native.errorsRead, 1);
      expect(manager.openedWalletsByPath, isEmpty);
    });
  }

  test('checks legacy Android migration before opening a missing source', () async {
    final events = <String>[];
    manager.wmPtr = _MigrationManager(events);
    await expectLater(_MigrationService(events).getWalletGroupSeed('missing-source', 'password'),
        throwsStateError);
    expect(events, ['repair:missing-source', 'native open']);
  });
}
