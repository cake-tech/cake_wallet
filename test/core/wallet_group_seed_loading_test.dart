import 'package:cake_wallet/core/key_service.dart';
import 'package:cake_wallet/core/wallet_loading_service.dart';
import 'package:cake_wallet/entities/preferences_key.dart';
import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:cw_core/wallet_service.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _KeyService extends Mock implements KeyService {}
class _WalletService extends Mock implements WalletService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences preferences;
  late _KeyService keys;
  late _WalletService wallets;
  late WalletLoadingService loader;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      PreferencesKey.currentWalletName: 'current',
      PreferencesKey.moneroWalletUpdateV1Key('source'): false,
    });
    preferences = await SharedPreferences.getInstance();
    keys = _KeyService();
    wallets = _WalletService();
    loader = WalletLoadingService(preferences, keys, (_) => wallets);
  });

  test('seed reuse does not migrate a Monero password with an unset migration flag', () async {
    when(() => wallets.getWalletGroupSeed('source', 'password'))
        .thenAnswer((_) async => 'original mnemonic');

    expect(await loader.getWalletSeed(WalletType.monero, 'source', password: 'password'),
        'original mnemonic');
    verifyNoMoreInteractions(keys);
    expect(preferences.getBool(PreferencesKey.moneroWalletUpdateV1Key('source')), isFalse);
    expect(preferences.getString(PreferencesKey.currentWalletName), 'current');
  });

  test('wrong password propagates without recovery, another wallet, or preference changes', () async {
    final error = StateError('Incorrect password');
    when(() => wallets.getWalletGroupSeed('source', 'wrong')).thenThrow(error);
    await expectLater(loader.getWalletSeed(WalletType.monero, 'source', password: 'wrong'),
        throwsA(same(error)));
    verify(() => wallets.getWalletGroupSeed('source', 'wrong')).called(1);
    verifyNoMoreInteractions(wallets);
    verifyNoMoreInteractions(keys);
    expect(preferences.getString(PreferencesKey.currentWalletName), 'current');
  });

  test('retains stored-password loading on other platforms', () async {
    when(() => keys.getWalletPassword(walletName: 'source')).thenAnswer((_) async => 'stored');
    when(() => wallets.getWalletGroupSeed('source', 'stored'))
        .thenAnswer((_) async => 'original mnemonic');
    expect(await loader.getWalletSeed(WalletType.bitcoin, 'source'), 'original mnemonic');
  });

  for (final seed in <String?>[null, '', '   ']) {
    test('rejects missing seed: $seed', () async {
      when(() => wallets.getWalletGroupSeed('source', 'password')).thenAnswer((_) async => seed);
      await expectLater(loader.getWalletSeed(WalletType.monero, 'source', password: 'password'),
          throwsA(isA<WalletOpenException>().having(
              (error) => error.toString(), 'message', 'Unable to retrieve wallet seed')));
    });
  }
}
