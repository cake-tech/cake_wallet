
import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_message_sign.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_core/db/sqlite.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

import "helpers/fakes.dart";
import "helpers/fixtures.dart";

final _receive = testP2wpkhAddresses("m/84'/0'/0'/0", 3);
final _change = testP2wpkhAddresses("m/84'/0'/0'/1", 3);

ElectrumWallet _wallet(List<BitcoinAddressRecord> records) {
  final walletInfo = testWalletInfo("sign_message_test");
  return testElectrumWallet(walletInfo: walletInfo)
    ..walletAddresses = TestBitcoinAddresses(walletInfo, masterHd: testMaster, records: records);
}

void main() {
  group("getSigningAddressRecord", () {
    final receive = testRecord(_receive[0]);
    final change = testRecord(_change[0], isHidden: true);
    final taproot = testRecord(
      "bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0",
      type: SegwitAddresType.p2tr,
    );
    final mweb = BitcoinAddressRecord(
      "ltcmweb1qqexample",
      index: 0,
      type: SegwitAddresType.mweb,
      network: null,
    );
    final walletAddresses = [receive, change, taproot, mweb];

    test("blank address still uses the main key", () {
      for (final address in [null, "", "   "]) {
        expect(
          getSigningAddressRecord(address: address, walletAddresses: walletAddresses),
          isNull,
        );
      }
      expect(getSigningAddressRecord(address: null, walletAddresses: []), isNull);
    });

    test("refuses an address the wallet does not hold", () {
      expect(
        () => getSigningAddressRecord(
          address: "sp1qqexample",
          walletAddresses: walletAddresses,
        ),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        () => getSigningAddressRecord(address: receive.address, walletAddresses: []),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test("refuses taproot and MWEB addresses the wallet holds", () {
      for (final record in [taproot, mweb]) {
        expect(
          () => getSigningAddressRecord(address: record.address, walletAddresses: walletAddresses),
          throwsA(isA<UnsupportedError>()),
        );
      }
    });

    test("returns the held record for a receive or change address", () {
      expect(
        getSigningAddressRecord(address: receive.address, walletAddresses: walletAddresses),
        same(receive),
      );
      expect(
        getSigningAddressRecord(address: change.address, walletAddresses: walletAddresses),
        same(change),
      );
    });

    test("ignores whitespace around a pasted address", () {
      expect(
        getSigningAddressRecord(
          address: "  ${receive.address}\n",
          walletAddresses: walletAddresses,
        ),
        same(receive),
      );
    });
  });

  group("ElectrumWallet.signMessage", () {
    setUpAll(() async {
      sqfliteFfiInit();
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await db!.execute(
        "CREATE TABLE walletInfoAddress "
        "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
        "address TEXT)",
      );
    });

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test("signs receive and change addresses with their own keys", () async {
      final receive = _receive[1];
      final change = _change[1];
      final wallet = _wallet([
        testRecord(receive, index: 1),
        testRecord(change, index: 1, isHidden: true),
      ]);

      final receiveSignature = await wallet.signMessage("test", address: receive);
      final changeSignature = await wallet.signMessage("test", address: change);

      expect(await wallet.verifyMessage("test", receiveSignature, address: receive), isTrue);
      expect(await wallet.verifyMessage("test", changeSignature, address: change), isTrue);
      expect(await wallet.verifyMessage("test", changeSignature, address: receive), isFalse);
    });

    test("refuses an address the wallet does not hold", () async {
      final wallet = _wallet([testRecord(_receive[1], index: 1)]);

      await expectLater(
        wallet.signMessage("test", address: _receive[2]),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
