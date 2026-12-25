import 'dart:convert';
import 'dart:io';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/electrum_wallet_snapshot.dart';
import 'package:cw_core/encryption_file_utils.dart';
import 'package:cw_core/pathForWallet.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

class _PlainEncryptionFileUtils extends EncryptionFileUtils {
  final Map<String, String> files = {};

  @override
  Future<String> read({required String path, required String password}) async => files[path]!;

  @override
  Future<void> write({required String path, required String password, required String data}) async {
    files[path] = data;
  }
}

void main() {
  late _PlainEncryptionFileUtils fileUtils;

  setUpAll(() {
    final root = Directory.systemTemp.createTempSync('cw_snapshot_birthday_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory('${root.path}/cake_wallet').createSync(recursive: true);
  });

  setUp(() => fileUtils = _PlainEncryptionFileUtils());

  Future<ElectrumWalletSnapshot> loadWith(Map<String, Object?> data) async {
    const name = 'birthday_test_wallet';
    final path = await pathForWallet(name: name, type: WalletType.bitcoin);
    await fileUtils.write(path: path, password: '', data: json.encode(data));

    return ElectrumWalletSnapshot.load(
        fileUtils, name, WalletType.bitcoin, '', BitcoinNetwork.mainnet);
  }

  test('a snapshot saved before the birthday flag existed is not pending', () async {
    final snapshot = await loadWith({'xpub': 'xpub-placeholder'});

    expect(snapshot.birthdayPending, isFalse);
  });

  test('a pending birthday survives a save and load', () async {
    final snapshot = await loadWith({'xpub': 'xpub-placeholder', 'birthdayPending': true});

    expect(snapshot.birthdayPending, isTrue);
  });
}
