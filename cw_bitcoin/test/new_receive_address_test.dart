import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_receive_page_option.dart";
import "package:cw_bitcoin/bitcoin_wallet_addresses.dart";
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/payjoin/manager.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/unspent_coins_info.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";
import "package:hive/hive.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

const _segwit = SegwitAddresType.p2wpkh;
const _taproot = SegwitAddresType.p2tr;
const _mweb = SegwitAddresType.mweb;

final _seed = Uint8List.fromList(List<int>.generate(64, (i) => i));
final _master = Bip32Slip10Secp256k1.fromSeed(_seed);

Bip32Slip10Secp256k1 _hd(String path) => _master.derivePath(path) as Bip32Slip10Secp256k1;

String _address(int index, BitcoinAddressType type, int account) {
  final hd = _hd("m/${purposeForType(type)}'/0'/$account'/0");
  if (type == P2pkhAddressType.p2pkh) {
    return generateP2PKHAddress(hd: hd, index: index, network: BitcoinNetwork.mainnet);
  }
  if (type == _taproot) {
    return generateP2TRAddress(hd: hd, index: index, network: BitcoinNetwork.mainnet);
  }
  return generateP2WPKHAddress(hd: hd, index: index, network: BitcoinNetwork.mainnet);
}

List<BitcoinAddressRecord> _stored(
  int count, {
  Set<int> used = const {},
  Map<int, String> labels = const {},
  BitcoinAddressType type = _segwit,
  int account = 0,
  bool isLegacyDerivation = false,
}) =>
    [
      for (var i = 0; i < count; i++)
        BitcoinAddressRecord(
          _address(i, type, account),
          index: i,
          type: type,
          accountIndex: account,
          isUsed: used.contains(i),
          isLegacyDerivation: isLegacyDerivation,
          name: labels[i] ?? "",
          network: BitcoinNetwork.mainnet,
        ),
    ];

class _NoPayjoin implements PayjoinManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoUnspentsBox implements Box<UnspentCoinsInfo> {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Wallet extends ElectrumWallet {
  _Wallet(WalletInfo walletInfo, _Addresses addresses)
      : super(
          password: "",
          walletInfo: walletInfo,
          derivationInfo: DerivationInfo(derivationType: DerivationType.bip39),
          unspentCoinsInfo: _NoUnspentsBox(),
          network: BitcoinNetwork.mainnet,
          encryptionFileUtils: encryptionFileUtilsFor(false),
          seedBytes: _seed,
          currency: CryptoCurrency.btc,
        ) {
    walletAddresses = addresses;
  }

  @override
  Future<void> save() async {}
}

class _Addresses extends BitcoinWalletAddresses {
  _Addresses(super.walletInfo, List<BitcoinAddressRecord> records, String accountPath)
      : super(
          accounts: ElectrumAccounts(
            primaryTypes: [_segwit, _taproot, _mweb, P2pkhAddressType.p2pkh],
            currency: CryptoCurrency.btc,
            accountHd: _hd(accountPath),
            masterHd: _master,
            coinType: 0,
          )
            ..getOrCreate(0)
            ..getOrCreate(1),
          network: BitcoinNetwork.mainnet,
          isHardwareWallet: false,
          payjoinManager: _NoPayjoin(),
          initialAddresses: records,
        );

  late final _Wallet wallet;

  @override
  Future<void> saveAddressesInBox() async {}

  int shown([BitcoinAddressType type = _segwit]) {
    final address = addressForType(type);
    return List.generate(
      80,
      (i) => i,
    ).firstWhere((i) => _address(i, type, currentAccountIndex) == address);
  }

  String addressForType(BitcoinAddressType type) =>
      addressFor(BitcoinReceivePageOption.fromType(type));

  /// What opening the Receive page does.
  void open() => address = latestAddress;

  /// A tap on "new address".
  Future<int> tap([BitcoinAddressType type = _segwit]) async {
    final handedOut = await wallet.generateNewAddress(
      BitcoinReceivePageOption.fromType(type),
      setAsActive: true,
    );
    expect(addressForType(type), handedOut, reason: "the page shows what it handed out");
    return _recordOf(handedOut).index;
  }

  /// Submitting the label of the "+" on the Addresses page.
  Future<BitcoinAddressRecord> add(String label) async => _recordOf(
        await wallet.generateNewAddress(BitcoinReceivePageOption.p2wpkh, label: label),
      );

  bool isNextPastGap([BitcoinAddressType type = _segwit]) =>
      wallet.isNextAddressPastGap(BitcoinReceivePageOption.fromType(type));

  BitcoinAddressRecord _recordOf(String address) =>
      allAddresses.firstWhere((r) => r.address == address);

  Future<List<int>> taps(int count, [BitcoinAddressType type = _segwit]) async => [
        for (var i = 0; i < count; i++) await tap(type),
      ];

  void pay(int index) =>
      allAddresses.firstWhere((r) => r.address == _address(index, _segwit, 0)).setAsUsed();
}

Future<_Addresses> _wallet(
  List<BitcoinAddressRecord> records, {
  String accountPath = "m/0'",
  WalletType walletType = WalletType.bitcoin,
  BitcoinAddressType? savedType,
}) async {
  final walletInfo = WalletInfo.external(
    id: "new_receive_address_test",
    name: "new_receive_address_test",
    type: walletType,
    isRecovery: false,
    restoreHeight: 0,
    date: DateTime(2026),
    dirPath: "",
    path: "",
    address: "",
  )..addressPageType = savedType?.toString();
  final addresses = _Addresses(walletInfo, records, accountPath);
  addresses.wallet = _Wallet(walletInfo, addresses);
  // The constructor loads the used, hidden and manual addresses, let that finish first
  await walletInfo.getManualAddresses();
  return addresses;
}

List<int> _range(int from, int to) => [for (var i = from; i <= to; i++) i];

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute(
      "CREATE TABLE IF NOT EXISTS walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
  });

  group("a new address comes from the stored unused ones first", () {
    test("a new wallet goes 0, 1, 2, 3 and derives nothing", () async {
      final addresses = await _wallet(_stored(22))
        ..open();

      expect(addresses.shown(), 0);
      expect(await addresses.taps(3), [1, 2, 3]);
      expect(addresses.allAddresses, hasLength(22));
    });

    test("it derives in order once they run out", () async {
      final addresses = await _wallet(_stored(22))
        ..open();

      expect(await addresses.taps(24), _range(1, 24));
    });

    test("used, labelled and hidden ones are skipped", () async {
      final addresses = await _wallet(_stored(42, used: {0, 2}, labels: {4: "Alice"}));
      addresses.hiddenAddresses.add(_address(5, _segwit, 0));
      addresses.open();

      expect(addresses.shown(), 3);
      expect(await addresses.taps(2), [6, 7]);
    });

    test("a labelled one takes the next free address and leaves the page alone", () async {
      final addresses = await _wallet(_stored(22))
        ..open();

      final labelled = await addresses.add("Carol");

      expect(labelled.index, 1);
      expect(labelled.name, "Carol");
      expect(addresses.shown(), 0);
      expect(await addresses.tap(), 2);
    });

    test("adding one without a label shows it on the Receive page", () async {
      final addresses = await _wallet(_stored(22))
        ..open();

      final added = await addresses.add("");

      expect(added.index, 1);
      expect(addresses.shown(), 1);
      expect((await addresses.add("")).index, 2);
      expect(await addresses.tap(), 3);
    });

    test("adding one without a label after the stored ones run out shows it too", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      await addresses.taps(21);

      final added = await addresses.add("");

      expect(added.index, 22);
      expect(addresses.shown(), 22);
    });

    test("a restart doesn't hand them out again", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      await addresses.taps(3);
      await addresses.add("");

      final reopened = await _wallet([
        for (final record in addresses.allAddresses)
          BitcoinAddressRecord.fromJSON(record.toJSON(), network: BitcoinNetwork.mainnet),
      ])
        ..open();

      expect(reopened.shown(), 4, reason: "it opens on the last one handed out");
      expect(await reopened.tap(), 5);
    });

    test("an address the page showed isn't handed out as new after going back", () async {
      final addresses = await _wallet(_stored(22, used: {5}))
        ..open();
      expect(await addresses.taps(2), [7, 8]);
      addresses.pay(8);
      expect(addresses.shown(), 9);

      addresses.address = _address(7, _segwit, 0);

      expect(await addresses.tap(), 10);
    });

    test("a label that is cleared doesn't put it back in the order", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      final labelled = await addresses.add("Carol");

      addresses.updateAddress(labelled.address, "");

      expect(await addresses.tap(), 2);
    });

    test("going back to an older address never hands one out twice", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      await addresses.taps(5);

      addresses.address = _address(2, _segwit, 0);

      expect(addresses.shown(), 2);
      expect(await addresses.tap(), 6);
    });

    test("it works with automatic new addresses off", () async {
      final addresses = await _wallet(_stored(22))
        ..isEnabledAutoGenerateSubaddress = false;

      expect(await addresses.taps(2), [1, 2]);
    });

    test("each address type and account has its own order", () async {
      final addresses = await _wallet([
        ..._stored(22),
        ..._stored(22, type: _taproot, used: {0}),
        ..._stored(22, account: 1),
      ])
        ..open();

      expect(await addresses.taps(4), [1, 2, 3, 4]);
      expect(await addresses.taps(2, _taproot), [2, 3]);

      addresses.currentAccountIndex = 1;
      expect(await addresses.taps(2), [1, 2]);

      addresses.currentAccountIndex = 0;
      expect(addresses.shown(), 4);
      expect(await addresses.tap(), 5);
    });

    test("SegWit addresses saved from another path are never handed out", () async {
      final otherPath = _hd("m/44'/0'/0'/0");
      final addresses = await _wallet([
        for (var i = 0; i < 22; i++)
          BitcoinAddressRecord(
            generateP2WPKHAddress(hd: otherPath, index: i, network: BitcoinNetwork.mainnet),
            index: i,
            type: _segwit,
            network: BitcoinNetwork.mainnet,
          ),
      ]);

      expect(await addresses.tap(), 22);
      expect(addresses.address, _address(22, _segwit, 0));
    });

    test("MWEB still derives, a gap scan doesn't find those", () async {
      final addresses = await _wallet(
        _stored(42, type: _mweb, used: {0}),
        walletType: WalletType.litecoin,
      );

      expect(await addresses.tap(_mweb), 42);
      expect(addresses.isNextPastGap(_mweb), isFalse);
    });
  });

  group("after a payment to the address on screen", () {
    test("the page moves on to the one after it", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      await addresses.taps(3);

      addresses.pay(3);

      expect(addresses.shown(), 4);
      addresses.open();
      expect(await addresses.tap(), 5);
    });

    test("it moves on even when that was the last stored one", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      await addresses.taps(21);

      addresses.pay(21);
      addresses.open();

      expect(addresses.shown(), 22);
      await Future<void>.delayed(Duration.zero);
      expect(addresses.shown(), 22);
      expect(await addresses.tap(), 23);
    });

    test("an address the page derived in the same turn is the one marked handed out", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      await addresses.taps(21);
      addresses.pay(21);

      final shownAddress = addresses.addressForType(_segwit);
      final handedOut = addresses.nextReceiveAddress(_segwit);
      await Future<void>.delayed(Duration.zero);

      expect(handedOut.address, shownAddress);
      expect(addresses.allAddresses.where((r) => r.address == shownAddress).single.isHandedOut,
          isTrue);
    });

    test("an older address being paid doesn't change the page", () async {
      final addresses = await _wallet(_stored(22))
        ..open();
      await addresses.taps(3);

      addresses.pay(1);

      expect(addresses.shown(), 3);
    });
  });

  group("a payment a restore wouldn't find doesn't pull new addresses after it", () {
    test("only receive/22 used: back to 0", () async {
      final addresses = await _wallet(_stored(42, used: {22}))
        ..open();

      expect(addresses.shown(), 0);
      expect(await addresses.taps(2), [1, 2]);
    });

    test("receive/0 and 22 used: goes on from 0 until 22 is in reach", () async {
      final addresses = await _wallet(_stored(62, used: {0, 22}))
        ..open();

      expect(addresses.shown(), 1);
      expect(await addresses.tap(), 2);

      addresses.pay(2);

      expect(addresses.shown(), 23);
    });
  });

  test("notes stay keyed on the type an older version saved", () async {
    final addresses = await _wallet(_stored(22), savedType: _taproot)
      ..open();

    await addresses.setAddressType(_segwit);

    expect(addresses.addressPageType, _segwit);
    expect(addresses.primaryAddress, _address(0, _taproot, 0));
    expect(addresses.walletInfo.addressPageType, _taproot.toString());
    expect((await _wallet(_stored(22))).primaryAddress, _address(0, _segwit, 0));
  });

  test("on an account without the saved type the notes key is that account's SegWit one", () async {
    final addresses = await _wallet(_stored(22), savedType: _taproot)
      ..open();

    addresses.currentAccountIndex = 1;
    expect(addresses.primaryAddress, _address(0, _segwit, 1));

    addresses.currentAccountIndex = 0;
    expect(addresses.primaryAddress, _address(0, _taproot, 0));
  });

  test("picking a used address moves a reaction on it once", () async {
    final addresses = await _wallet(_stored(22, used: {3}))
      ..open();
    final seen = <String>[];
    final dispose = reaction<String>(
      (_) => addresses.addressFor(BitcoinReceivePageOption.p2wpkh),
      seen.add,
    );
    addTearDown(dispose);

    addresses.address = _address(3, _segwit, 0);
    addresses.address = _address(3, _segwit, 0);

    expect(seen, [_address(3, _segwit, 0)]);
  });

  test("a payment to the shown address is seen by a reaction on it", () async {
    final addresses = await _wallet(_stored(22))
      ..open();
    final seen = <String>[];
    final dispose = reaction<String>(
      (_) => addresses.addressFor(BitcoinReceivePageOption.p2wpkh),
      seen.add,
    );
    addTearDown(dispose);

    addresses.pay(0);

    expect(seen, [_address(1, _segwit, 0)]);
  });

  test("a label set after a tap keeps that address on screen after a restart", () async {
    final records = _stored(22, labels: {3: "Bob"});
    for (final record in records.where((r) => r.index >= 1 && r.index <= 3)) {
      record.isHandedOut = true;
    }

    final addresses = await _wallet(records)
      ..open();

    expect(addresses.shown(), 3);
  });

  test("a label set on the shown address keeps it on screen after a restart", () async {
    final addresses = await _wallet(_stored(22, used: {0}, labels: {1: "Savings"}))
      ..open();

    expect(addresses.shown(), 1);
  });

  test("with every address in reach handed out it doesn't show one past the gap", () async {
    final records = _stored(22, used: {0});
    for (final record in records.where((r) => r.index >= 1 && r.index <= 20)) {
      record.isHandedOut = true;
    }

    final addresses = await _wallet(records)
      ..open();

    expect(addresses.shown(), 20);
    expect(addresses.isNextPastGap(), isTrue);
  });

  group("isNextAddressPastGap", () {
    Future<List<int>> warnedTaps(_Addresses addresses, int count) async {
      final warned = <int>[];
      for (var i = 0; i < count; i++) {
        final isPastGap = addresses.isNextPastGap();
        final index = await addresses.tap();
        if (isPastGap) {
          warned.add(index);
        }
      }
      return warned;
    }

    test("starts at the 21st address of a new wallet", () async {
      final addresses = await _wallet(_stored(22))
        ..open();

      expect(await warnedTaps(addresses, 23), [20, 21, 22, 23]);
    });

    test("a payment moves it on", () async {
      final addresses = await _wallet(_stored(22, used: {5}))
        ..open();

      expect(await warnedTaps(addresses, 21), [26, 27]);
    });

    test("an old wallet whose addresses load as legacy derives past them, so it asks", () async {
      const type = P2pkhAddressType.p2pkh;
      final addresses = await _wallet(
        _stored(22, used: {0}, type: type, isLegacyDerivation: true),
        accountPath: "m/44'/0'/0'",
      );

      expect(addresses.shown(type), 1, reason: "opening the page derives nothing");
      expect(addresses.isNextPastGap(type), isTrue);
      expect(addresses.nextReceiveAddress(type).index, 22);
    });
  });
}
