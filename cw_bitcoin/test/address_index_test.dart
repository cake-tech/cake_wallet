import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/electrum_wallet_addresses.dart";
import "package:cw_bitcoin/utils.dart";
import "package:flutter_test/flutter_test.dart";

import "helpers/fakes.dart";
import "helpers/fixtures.dart";

final Bip32Slip10Secp256k1 _p2wpkhReceiveHd = testHd("m/84'/0'/0'/0");
final Bip32Slip10Secp256k1 _p2wpkhChangeHd = testHd("m/84'/0'/0'/1");
final Bip32Slip10Secp256k1 _p2pkhReceiveHd = testHd("m/44'/0'/0'/0");
final Bip32Slip10Secp256k1 _p2pkhChangeHd = testHd("m/44'/0'/0'/1");

BitcoinAddressRecord _record(
  int index, {
  BitcoinAddressType type = SegwitAddresType.p2wpkh,
  bool isHidden = false,
  bool isLegacyDerivation = false,
  bool isUsed = false,
  int accountIndex = 0,
}) {
  final Bip32Slip10Secp256k1 hd = testHd(
    "m/1'/${type == P2pkhAddressType.p2pkh ? 44 : 84}'/$accountIndex'"
    "/${isLegacyDerivation ? 1 : 0}'/${isHidden ? 1 : 0}",
  );
  final String address = type == P2pkhAddressType.p2pkh
      ? generateP2PKHAddress(hd: hd, index: index, network: BitcoinNetwork.mainnet)
      : generateP2WPKHAddress(hd: hd, index: index, network: BitcoinNetwork.mainnet);

  return BitcoinAddressRecord(
    address,
    index: index,
    type: type,
    isHidden: isHidden,
    isLegacyDerivation: isLegacyDerivation,
    isUsed: isUsed,
    accountIndex: accountIndex,
    network: BitcoinNetwork.mainnet,
  );
}

List<BitcoinAddressRecord> _range(
  int start,
  int end, {
  BitcoinAddressType type = SegwitAddresType.p2wpkh,
  bool isHidden = false,
  bool isLegacyDerivation = false,
  bool isUsed = false,
  int accountIndex = 0,
}) =>
    [
      for (int i = start; i < end; i++)
        _record(
          i,
          type: type,
          isHidden: isHidden,
          isLegacyDerivation: isLegacyDerivation,
          isUsed: isUsed,
          accountIndex: accountIndex,
        ),
    ];

Future<TestBitcoinAddresses> _addresses(
  List<BitcoinAddressRecord> records, {
  BitcoinAddressType addressPageType = SegwitAddresType.p2wpkh,
  bool legacyIsSameChain = false,
}) async {
  final walletInfo = testWalletInfo("address_index_test", addressPageType: addressPageType);
  final addresses = TestBitcoinAddresses(
    walletInfo,
    records: records,
    accounts: testBitcoinAccounts(
      primaryTypes: [SegwitAddresType.p2wpkh, P2pkhAddressType.p2pkh],
      accountHd: legacyIsSameChain ? testHd("m/84'/0'/0'") : testHd("m/0'"),
    ),
  );
  await walletInfo.getManualAddresses();
  return addresses;
}

List<int> _indexes(Iterable<BaseBitcoinAddressRecord> records) =>
    records.map((record) => record.index).toList();

void main() {
  setUpAll(openTestDatabase);

  group("nextIndexOf", () {
    test("is 0 for an empty branch", () {
      expect(nextIndexOf(<BitcoinAddressRecord>[]), 0);
    });

    test("is the length for a contiguous branch", () {
      expect(nextIndexOf(_range(0, 22)), 22);
    });

    test("continues after the highest index when lower indexes are missing", () {
      expect(nextIndexOf([..._range(0, 22), _record(44)]), 45);
    });

    test("is not pushed ahead by a duplicated index", () {
      expect(nextIndexOf([..._range(0, 3), _record(2, isLegacyDerivation: true)]), 3);
    });

    test("does not depend on the order of the records", () {
      expect(nextIndexOf([_record(7), _record(2), _record(5)]), 8);
    });
  });

  group("firstFreeIndex", () {
    test("is 0 when nothing is taken", () {
      expect(firstFreeIndex(<int>{}), 0);
    });

    test("is the next index for a contiguous set", () {
      expect(firstFreeIndex({0, 1, 2}), 3);
    });

    test("fills the lowest hole", () {
      expect(firstFreeIndex({0, 1, 2, 4, 44}), 3);
    });

    test("is 0 when index 0 is missing", () {
      expect(firstFreeIndex({1, 2, 3}), 0);
    });
  });

  group("generateNewAddress", () {
    test("ignores legacy records that derive different keys", () async {
      final TestBitcoinAddresses addresses = await _addresses(
        [
          ..._range(0, 22, type: P2pkhAddressType.p2pkh),
          ..._range(0, 22, type: P2pkhAddressType.p2pkh, isLegacyDerivation: true),
        ],
        addressPageType: P2pkhAddressType.p2pkh,
      );

      final BaseBitcoinAddressRecord address = addresses.generateNewAddress();

      expect(address.index, 22);
      expect(
        address.address,
        generateP2PKHAddress(hd: _p2pkhReceiveHd, index: 22, network: BitcoinNetwork.mainnet),
      );
    });

    test("counts legacy records that derive the same keys", () async {
      final TestBitcoinAddresses addresses = await _addresses(
        [
          ..._range(0, 3),
          ..._range(0, 5, isLegacyDerivation: true),
        ],
        legacyIsSameChain: true,
      );

      expect(addresses.generateNewAddress().index, 5);
    });

    test("fills a hole left on the branch", () async {
      final TestBitcoinAddresses addresses = await _addresses([..._range(0, 22), _record(44)]);

      expect(addresses.generateNewAddress().index, 22);
      await Future<void>.delayed(Duration.zero);
      expect(addresses.generateNewAddress().index, 23);
    });

    test("ignores change records and other address types", () async {
      final TestBitcoinAddresses addresses = await _addresses([
        ..._range(0, 2),
        ..._range(0, 10, isHidden: true),
        ..._range(0, 10, type: P2pkhAddressType.p2pkh),
      ]);

      expect(addresses.generateNewAddress().index, 2);
    });

    test("ignores records of other accounts", () async {
      final TestBitcoinAddresses addresses = await _addresses([
        ..._range(0, 2),
        ..._range(0, 10, accountIndex: 1),
      ]);

      expect(addresses.generateNewAddress().index, 2);
    });

    test("starts at 0 on an empty branch", () async {
      final TestBitcoinAddresses addresses = await _addresses(<BitcoinAddressRecord>[]);

      expect(addresses.generateNewAddress().index, 0);
    });
  });

  group("getChangeAddress", () {
    test("creates new change addresses from the lowest free index", () async {
      final TestBitcoinAddresses addresses = await _addresses([
        ..._range(0, 30),
        ..._range(0, 3, isHidden: true, isUsed: true),
        _record(5, isHidden: true, isUsed: true),
      ]);

      final BitcoinAddressRecord address = await addresses.getChangeAddress();

      expect(address.index, 3);
      expect(address.isHidden, isTrue);
      expect(
        address.address,
        generateP2WPKHAddress(hd: _p2wpkhChangeHd, index: 3, network: BitcoinNetwork.mainnet),
      );
    });
  });

  group("discoverAddressesBatch", () {
    test("starts at 0 on an empty branch", () async {
      final TestBitcoinAddresses addresses = await _addresses(<BitcoinAddressRecord>[]);

      final List<BitcoinAddressRecord> discovered = await addresses.discoverAddressesBatch(
        <BitcoinAddressRecord>[],
        false,
        (_) async => <String>{},
        isLegacyDerivation: false,
      );

      expect(_indexes(discovered), List<int>.generate(20, (i) => i));
    });

    test("continues at the length of a contiguous branch", () async {
      final List<BitcoinAddressRecord> branch = _range(0, 22);
      final TestBitcoinAddresses addresses = await _addresses(branch);

      final List<BitcoinAddressRecord> discovered = await addresses.discoverAddressesBatch(
        branch,
        false,
        (_) async => <String>{},
        isLegacyDerivation: false,
      );

      expect(_indexes(discovered), List<int>.generate(20, (i) => 22 + i));
    });

    test("continues after the highest index of a branch with a hole", () async {
      final List<BitcoinAddressRecord> branch = [..._range(0, 22), _record(44)];
      final TestBitcoinAddresses addresses = await _addresses(branch);

      final List<BitcoinAddressRecord> discovered = await addresses.discoverAddressesBatch(
        branch,
        false,
        (_) async => <String>{},
        isLegacyDerivation: false,
      );

      expect(_indexes(discovered), List<int>.generate(20, (i) => 45 + i));
    });

    test("keeps going from the highest index while the gap has a used address", () async {
      final List<BitcoinAddressRecord> branch = [..._range(0, 22), _record(44)];
      final TestBitcoinAddresses addresses = await _addresses(branch);
      final String usedAddress =
          generateP2WPKHAddress(hd: _p2wpkhReceiveHd, index: 50, network: BitcoinNetwork.mainnet);

      final List<BitcoinAddressRecord> discovered = await addresses.discoverAddressesBatch(
        branch,
        false,
        (_) async => {usedAddress},
        isLegacyDerivation: false,
      );

      expect(_indexes(discovered), List<int>.generate(40, (i) => 45 + i));
    });

    test("continues after the highest change index", () async {
      final List<BitcoinAddressRecord> branch = [
        ..._range(0, 3, isHidden: true),
        _record(9, isHidden: true),
      ];
      final TestBitcoinAddresses addresses = await _addresses(branch);

      final List<BitcoinAddressRecord> discovered = await addresses.discoverAddressesBatch(
        branch,
        true,
        (_) async => <String>{},
        isLegacyDerivation: false,
      );

      expect(_indexes(discovered), List<int>.generate(20, (i) => 10 + i));
      expect(discovered.every((record) => record.isHidden), isTrue);
    });
  });

  group("discoverAddresses", () {
    test("continues after the highest index of a branch with a hole", () async {
      final List<BitcoinAddressRecord> branch = [..._range(0, 22), _record(44)];
      final TestBitcoinAddresses addresses = await _addresses(branch);

      await addresses.discoverAddresses(
        branch,
        false,
        (_) async => null,
        isLegacyDerivation: false,
      );

      expect(_indexes(branch.skip(23)), List<int>.generate(20, (i) => 45 + i));
    });
  });
}
