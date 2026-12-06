import "dart:convert";
import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/address_from_output.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_transaction_credentials.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/bitcoin_wallet.dart";
import "package:cw_bitcoin/electrum.dart" show ElectrumClient;
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/electrum_wallet_addresses.dart";
import "package:cw_bitcoin/exceptions.dart";
import "package:cw_bitcoin/lightning/lightning_addres_type.dart";
import "package:cw_bitcoin/litecoin_wallet.dart";
import "package:cw_bitcoin/litecoin_wallet_addresses.dart";
import "package:cw_bitcoin/pending_bitcoin_transaction.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/payjoin_session.dart";
import "package:cw_core/unspent_coins_info.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:hive/hive.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

const _network = BitcoinNetwork.mainnet;
const _bip86 = "m/86'/0'/0'";
const _bip84 = "m/84'/0'/0'";
const _bip84Account1 = "m/84'/0'/1'";
const _bip84Litecoin = "m/84'/2'/0'";
const _electrum = "m/0'";

final _seed = Uint8List.fromList(List<int>.generate(64, (i) => i));
final _master = Bip32Slip10Secp256k1.fromSeed(_seed);
final _stranger = Bip32Slip10Secp256k1.fromSeed(List<int>.filled(64, 7));
final _chains = <String, Bip32Slip10Secp256k1>{};

ECPublic _key(String chain, int index) {
  final hd = _chains.putIfAbsent(chain, () => _master.derivePath(chain) as Bip32Slip10Secp256k1);
  return ECPublic.fromBip32(hd.childKey(Bip32KeyIndex(index)).publicKey);
}

String _addressOf(
  ECPublic key,
  BitcoinAddressType type, {
  BasedUtxoNetwork network = _network,
}) {
  final BitcoinBaseAddress address;
  if (type == SegwitAddresType.p2tr) {
    address = key.toTaprootAddress();
  } else if (type == SegwitAddresType.p2wsh) {
    address = key.toP2wshAddress();
  } else if (type == P2pkhAddressType.p2pkh) {
    address = key.toP2pkhAddress();
  } else if (type == P2shAddressType.p2wpkhInP2sh) {
    address = key.toP2wpkhInP2sh();
  } else {
    address = key.toP2wpkhAddress();
  }
  return address.toAddress(network);
}

String _address(
  String chain,
  int index, [
  BitcoinAddressType type = SegwitAddresType.p2wpkh,
]) =>
    _addressOf(_key(chain, index), type);

/// The address [path], a chain and an index, derives for [type] from the test seed.
String _addressAtPath(String path, BitcoinAddressType type) {
  final split = path.lastIndexOf("/");
  return _address(path.substring(0, split), int.parse(path.substring(split + 1)), type);
}

/// Where [address] sits among the first 60 addresses of [chain], if it does.
int? _indexOn(String chain, String address, [BitcoinAddressType type = SegwitAddresType.p2wpkh]) {
  for (var index = 0; index < 60; index++) {
    if (_address(chain, index, type) == address) {
      return index;
    }
  }
  return null;
}

String _strangerAddress(int index) => _addressOf(
      ECPublic.fromBip32(
        (_stranger.derivePath("$_bip84/0/$index") as Bip32Slip10Secp256k1).publicKey,
      ),
      SegwitAddresType.p2wpkh,
    );

final _destination = _strangerAddress(0);

/// A P2WPKH address from another seed, which none of the wallet's paths derive.
final _foreignAddress = _strangerAddress(5);

const _airGappedSigners = [
  HardwareWalletType.cupcake,
  HardwareWalletType.coldcard,
  HardwareWalletType.keystone,
  HardwareWalletType.seedsigner,
];

bool _isLegacyDefault(BitcoinAddressType type) =>
    type != SegwitAddresType.p2wpkh && type != SegwitAddresType.p2wsh;

/// A record as the wallet file holds it. Apps before v6.1.0 saved no derivation label at all;
/// later ones re-save the label the record loaded with.
BitcoinAddressRecord _saved(
  String address, {
  required int index,
  required bool isHidden,
  BitcoinAddressType type = SegwitAddresType.p2wpkh,
  bool? isLegacyDerivation,
  bool? isDerivationChecked,
  BasedUtxoNetwork network = _network,
}) =>
    BitcoinAddressRecord.fromJSON(
      json.encode({
        "address": address,
        "index": index,
        "isHidden": isHidden,
        "isUsed": false,
        "txCount": 0,
        "name": "",
        "balance": 0,
        "type": type.toString(),
        if (isLegacyDerivation != null) "isLegacyDerivation": isLegacyDerivation,
        if (isDerivationChecked != null) "isDerivationChecked": isDerivationChecked,
      }),
      network: network,
    );

/// The addresses a wallet older than v6.1.0 derived from its own path [path]: 22 receive and 17
/// change addresses of each type.
List<BitcoinAddressRecord> _preV610(
  String path, {
  List<BitcoinAddressType> types = const [SegwitAddresType.p2wpkh, SegwitAddresType.p2tr],
  bool resaved = false,
}) =>
    [
      for (final type in types)
        for (final isHidden in [false, true])
          for (var index = 0; index < (isHidden ? 17 : 22); index++)
            _saved(
              _address("$path/${isHidden ? 1 : 0}", index, type),
              index: index,
              isHidden: isHidden,
              type: type,
              isLegacyDerivation: resaved ? _isLegacyDefault(type) : null,
            ),
    ];

class _NoBox<T> implements Box<T> {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A Bitcoin wallet with its coins and transactions set by the test instead of a server.
class _Wallet extends BitcoinWallet {
  _Wallet({
    required super.walletInfo,
    required super.derivationInfo,
    required List<BitcoinAddressRecord> addresses,
    super.seedBytes,
    super.xpub,
  }) : super(
          password: "",
          unspentCoinsInfo: _NoBox<UnspentCoinsInfo>(),
          payjoinBox: _NoBox<PayjoinSession>(),
          encryptionFileUtils: encryptionFileUtilsFor(false),
          initialAddresses: addresses,
          useLightning: false,
        );

  final transactions = <String, ElectrumTransactionBundle>{};

  @override
  Future<void> updateAllUnspents() async {}

  @override
  Future<ElectrumTransactionBundle> getTransactionExpanded({
    required String hash,
    int? height,
  }) async =>
      transactions[hash]!;
}

/// A Litecoin wallet with MWEB off and its coins set by the test instead of a server.
class _LitecoinWallet extends LitecoinWallet {
  _LitecoinWallet({required String path, required List<BitcoinAddressRecord> addresses})
      : super(
          password: "",
          walletInfo: _walletInfo(WalletType.litecoin),
          derivationInfo:
              DerivationInfo(derivationType: DerivationType.bip39, derivationPath: path),
          unspentCoinsInfo: _NoBox<UnspentCoinsInfo>(),
          encryptionFileUtils: encryptionFileUtilsFor(false),
          seedBytes: _seed,
          initialAddresses: addresses,
        );

  @override
  Future<void> updateAllUnspents() async {}
}

WalletInfo _walletInfo(
  WalletType type, {
  int currentAccountIndex = 0,
  HardwareWalletType? hardwareWalletType,
  BitcoinAddressType? addressPageType,
}) =>
    WalletInfo.external(
      id: "derivation_check_test",
      name: "derivation_check_test",
      type: type,
      isRecovery: false,
      restoreHeight: 0,
      date: DateTime(2026),
      dirPath: "",
      path: "",
      address: "",
      currentAccountIndex: currentAccountIndex,
      hardwareWalletType: hardwareWalletType,
    )..addressPageType = addressPageType?.toString();

/// Opens a wallet on [path] the way the app does once the wallet file is read. A wallet without a
/// seed watches the xpub of [xpubPath], or of [path].
Future<_Wallet> _open(
  List<BitcoinAddressRecord> addresses, {
  String path = _bip86,
  String? xpubPath,
  DerivationType derivationType = DerivationType.bip39,
  int currentAccountIndex = 0,
  HardwareWalletType? hardwareWalletType,
  bool watchOnly = false,
  BitcoinAddressType? addressPageType,
}) async {
  final hasSeed = !watchOnly && hardwareWalletType == null;
  final account = hasSeed ? null : _master.derivePath(xpubPath ?? path) as Bip32Slip10Secp256k1;
  final wallet = _Wallet(
    walletInfo: _walletInfo(
      WalletType.bitcoin,
      currentAccountIndex: currentAccountIndex,
      hardwareWalletType: hardwareWalletType,
      addressPageType: addressPageType,
    ),
    derivationInfo: DerivationInfo(derivationType: derivationType, derivationPath: path),
    addresses: addresses,
    seedBytes: hasSeed ? _seed : null,
    xpub: account?.publicKey.toExtended,
  )..currentChainTip = 900000;
  await wallet.walletAddresses.init();
  return wallet;
}

BitcoinAddressRecord _record(ElectrumWallet wallet, String address) =>
    wallet.walletAddresses.allAddresses.firstWhere((record) => record.address == address);

/// Whether the wallet signs for [record] with the key of [record]'s own address.
bool _signsFor(BitcoinWallet wallet, BitcoinAddressRecord record) {
  final hd = wallet.hdForAddressRecord(record: record).childKey(Bip32KeyIndex(record.index));
  return _addressOf(ECPublic.fromBip32(hd.publicKey), record.type) == record.address;
}

Script _script(String address, [BasedUtxoNetwork network = _network]) =>
    RegexUtils.addressTypeFromStr(address, network).toScriptPubKey();

var _parentCount = 0;

/// A coin: the first output of a transaction paying [value] to [address].
class _Coin {
  _Coin(this.address, this.value, {BasedUtxoNetwork network = _network})
      : parent = BtcTransaction(
          inputs: [
            TxInput(txId: (++_parentCount).toRadixString(16).padLeft(64, "0"), txIndex: 0),
          ],
          outputs: [
            TxOutput(amount: BigInt.from(value), scriptPubKey: _script(address, network)),
          ],
        );

  final String address;
  final int value;
  final BtcTransaction parent;

  String get hash => parent.txId();
}

/// A server that only knows the parent transactions of [coins], which an unsigned PSBT carries.
class _ParentsServer extends ElectrumClient {
  _ParentsServer(this.coins);

  final List<_Coin> coins;
  final requested = <String>[];

  @override
  Future<String> getTransactionHex({required String hash}) async {
    requested.add(hash);
    return coins.firstWhere((coin) => coin.hash == hash).parent.toHex();
  }
}

void _fund(ElectrumWallet wallet, List<_Coin> coins) {
  wallet.unspentCoins = [
    for (final coin in coins)
      BitcoinUnspent(_record(wallet, coin.address)..setAsUsed(), coin.hash, coin.value, 0)
        ..confirmations = 6,
  ];
}

BitcoinUnspent _unspent(ElectrumWallet wallet, _Coin coin) =>
    wallet.unspentCoins.firstWhere((unspent) => unspent.hash == coin.hash);

Future<PendingBitcoinTransaction> _send(
  ElectrumWallet wallet, {
  int? amount,
  String? to,
  CryptoCurrency currency = CryptoCurrency.btc,
}) async =>
    await wallet.createTransaction(
      BitcoinTransactionCredentials(
        [
          OutputInfo(
            address: to ?? _destination,
            sendAll: amount == null,
            isParsedAddress: false,
            cryptoAmount: Money.fromInt(amount ?? 0, currency),
          ),
        ],
        priority: BitcoinTransactionPriority.medium,
        feeRate: 5,
      ),
    ) as PendingBitcoinTransaction;

/// Records [pending] as broadcast: its transaction is what the server returns for its id, and the
/// coins it spends are gone from the wallet.
void _broadcast(_Wallet wallet, PendingBitcoinTransaction pending, List<_Coin> coins) {
  final tx = BtcTransaction.fromRaw(pending.hex);
  final parents = [
    for (final input in tx.inputs) coins.firstWhere((coin) => coin.hash == input.txId).parent,
  ];
  wallet.transactions[pending.id] = ElectrumTransactionBundle(
    tx,
    ins: parents,
    confirmations: 0,
    hex: pending.hex,
    insHex: [for (final parent in parents) parent.toHex()],
  );
  wallet.unspentCoins
      .removeWhere((unspent) => tx.inputs.any((input) => input.txId == unspent.hash));
}

/// Checks every input as a node does: each signature against the script and amount of the coin
/// it spends, with the scripts and amounts of all the inputs in a Taproot signature hash.
/// Returns the coins spent, in input order.
List<_Coin> _expectValidSignatures(
  PendingBitcoinTransaction pending,
  List<_Coin> coins, {
  BasedUtxoNetwork network = _network,
}) {
  final tx = BtcTransaction.fromRaw(pending.hex);
  final spent = [
    for (final input in tx.inputs)
      coins.firstWhere((coin) => coin.hash == input.txId && input.txIndex == 0),
  ];
  final scripts = [for (final coin in spent) _script(coin.address, network)];
  final amounts = [for (final coin in spent) BigInt.from(coin.value)];

  for (var i = 0; i < spent.length; i++) {
    final reason = "input $i, ${spent[i].address}";
    final stack = [for (final item in tx.witnesses[i].stack) BytesUtils.fromHexString(item)];
    final address = RegexUtils.addressTypeFromStr(spent[i].address, network);

    if (address.type == SegwitAddresType.p2tr) {
      final signature = stack.single;
      final digest = tx.getTransactionTaprootDigset(
        txIndex: i,
        scriptPubKeys: scripts,
        amounts: amounts,
        sighash: signature.length == 65 ? signature.last : BitcoinOpCodeConst.TAPROOT_SIGHASH_ALL,
      );
      final outputKey = ECPublic.fromHex("02${address.addressProgram}");
      expect(
        outputKey.verifySchnorrTransactionSignature(digest, signature, isTweak: false),
        isTrue,
        reason: reason,
      );
    } else {
      expect(address.type, SegwitAddresType.p2wpkh, reason: reason);
      final signature = stack[0];
      final key = ECPublic.fromBytes(stack[1]);
      expect(key.toP2wpkhAddress().toAddress(network), spent[i].address, reason: reason);
      final digest = tx.getTransactionSegwitDigit(
        txInIndex: i,
        script: key.toP2pkhAddress().toScriptPubKey(),
        amount: amounts[i],
        sighash: signature.last,
      );
      expect(key.verifyTransaactionSignature(digest, signature), isTrue, reason: reason);
    }
  }
  return spent;
}

List<String> _outputAddresses(
  PendingBitcoinTransaction pending, [
  BasedUtxoNetwork network = _network,
]) =>
    [
      for (final output in BtcTransaction.fromRaw(pending.hex).outputs)
        addressFromOutputScript(output.scriptPubKey, network),
    ];

/// A fee high enough that the replacement needs one more coin.
int _bumped(PendingBitcoinTransaction original) => original.fee.amount.toInt() + 2000;

String _changeOf(
  PendingBitcoinTransaction pending, {
  BasedUtxoNetwork network = _network,
  String? destination,
}) =>
    _outputAddresses(pending, network)
        .singleWhere((address) => address != (destination ?? _destination));

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute(
      "CREATE TABLE IF NOT EXISTS walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test("fixtures are what they claim", () {
    expect(_address("$_bip86/1", 0), isNot(_address("$_bip84/1", 0)));
    expect(_indexOn("$_bip86/0", _foreignAddress), isNull);
    expect(_indexOn("$_bip84/0", _foreignAddress), isNull);
    expect(_isLegacyDefault(SegwitAddresType.p2tr), isTrue);

    final old = _preV610(_bip86);
    expect(
      old.where((r) => r.type == SegwitAddresType.p2wpkh).every((r) => !r.isLegacyDerivation),
      isTrue,
      reason: "they load as standard, which is the bug",
    );
    expect(old.every((r) => !r.isDerivationChecked), isTrue);
  });

  group("on open, P2WPKH records a pre-v6.1.0 wallet derived from its own path", () {
    for (final resaved in [false, true]) {
      test(
          "are relabelled legacy and signed with their own key "
          "(${resaved ? "re-saved by v6.1.0+" : "as saved before v6.1.0"})", () async {
        final old = _preV610(_bip86, resaved: resaved);
        final wallet = await _open(old);

        for (final saved in old) {
          final record = _record(wallet, saved.address);
          expect(record.isLegacyDerivation, isTrue, reason: record.address);
          expect(_signsFor(wallet, record), isTrue, reason: record.address);
          if (record.type == SegwitAddresType.p2wpkh) {
            expect(record.isDerivationChecked, isTrue, reason: record.address);
          }
        }
      });
    }

    test("puts a change record saved as a receive one back on the change branch", () async {
      final wallet = await _open([
        _saved(_address("$_bip86/1", 5), index: 5, isHidden: false),
      ]);

      final record = _record(wallet, _address("$_bip86/1", 5));
      expect(record.isLegacyDerivation, isTrue);
      expect(record.isHidden, isTrue);
      expect(_signsFor(wallet, record), isTrue);
    });

    test("leave records that are on the standard path as they are", () async {
      final standard = [
        for (final isHidden in [false, true])
          _saved(
            _address("$_bip84/${isHidden ? 1 : 0}", 3),
            index: 3,
            isHidden: isHidden,
            isLegacyDerivation: false,
          ),
      ];
      final wallet = await _open([..._preV610(_bip86), ...standard]);

      for (final saved in standard) {
        final record = _record(wallet, saved.address);
        expect(record.isLegacyDerivation, isFalse);
        expect(record.isHidden, saved.isHidden);
        expect(record.isDerivationChecked, isTrue);
        expect(_signsFor(wallet, record), isTrue);
      }
    });

    test("leave a record no path of the wallet derives unchanged", () async {
      final wallet = await _open([
        ..._preV610(_bip86),
        _saved(_foreignAddress, index: 40, isHidden: false),
      ]);

      final record = _record(wallet, _foreignAddress);
      expect(record.isLegacyDerivation, isFalse);
      expect(record.isHidden, isFalse);
      expect(record.isDerivationChecked, isTrue);
      expect(_signsFor(wallet, record), isFalse);
    });

    test(
        "make room for the standard window from index 0, even next to standard records "
        "far up the branch", () async {
      final wallet = await _open([
        ..._preV610(_bip86),
        _saved(_address("$_bip84/0", 30), index: 30, isHidden: false, isLegacyDerivation: false),
        _saved(_address("$_bip84/1", 25), index: 25, isHidden: true, isLegacyDerivation: false),
      ]);

      for (final isHidden in [false, true]) {
        final standard = wallet.walletAddresses.allAddresses.where(
          (record) =>
              record.type == SegwitAddresType.p2wpkh &&
              !record.isLegacyDerivation &&
              record.isHidden == isHidden,
        );
        final window = isHidden ? 17 : 22;
        expect(
          standard.map((record) => record.index).toSet(),
          {for (var i = 0; i < window; i++) i, isHidden ? 25 : 30},
        );
        for (final record in standard) {
          expect(
            record.address,
            _address("$_bip84/${isHidden ? 1 : 0}", record.index),
            reason: "${record.index}",
          );
        }
      }
    });

    test("show a standard BIP84 address as the receive address, not an old one", () async {
      final wallet = await _open(_preV610(_bip86));

      expect(wallet.walletAddresses.address, _address("$_bip84/0", 0));
    });

    test("give Buy a standard BIP84 address, not an old one", () async {
      final wallet = await _open(_preV610(_bip86));

      expect(wallet.walletAddresses.addressForBuy, _address("$_bip84/0", 0));
    });

    final pagesWithoutOnChainAddress = <String, BitcoinAddressType>{
      "Silent Payments": SilentPaymentsAddresType.p2sp,
      "Lightning": LightningAddressType.p2l,
    };
    for (final page in pagesWithoutOnChainAddress.entries) {
      test("give a swap from the ${page.key} page a standard BIP84 address", () async {
        final wallet = await _open(_preV610(_bip86), addressPageType: page.value);

        expect(wallet.walletAddresses.addressPageType, page.value);
        expect(wallet.walletAddresses.addressForExchange, _address("$_bip84/0", 0));
      });
    }

    test("keep the address book's P2WPKH address standard once sync extends the old branch",
        () async {
      final wallet = await _open(_preV610(_bip86));
      final addresses = wallet.walletAddresses;
      final discovered = await addresses.discoverAddressesBatch(
        [
          for (final record in addresses.allAddresses)
            if (record.type == SegwitAddresType.p2wpkh &&
                record.isLegacyDerivation &&
                !record.isHidden)
              record,
        ],
        false,
        (_) async => <String>{},
        isLegacyDerivation: true,
      );
      expect(discovered.first.address, _address("$_bip86/0", 22));

      await addresses.updateAddressesInBox();

      final p2wpkhEntries =
          addresses.addressesMap.entries.where((entry) => entry.value.contains("P2WPKH"));
      expect(p2wpkhEntries, isNotEmpty);
      for (final entry in p2wpkhEntries) {
        expect(entry.key, _address("$_bip84/0", _record(wallet, entry.key).index));
      }
    });

    test("keep the address book's P2WSH address off the old branch", () async {
      final wallet = await _open(
        _preV610(_bip86, types: const [SegwitAddresType.p2wpkh, SegwitAddresType.p2wsh]),
      );

      await wallet.walletAddresses.updateAddressesInBox();

      final p2wsh = wallet.walletAddresses.addressesMap.entries
          .singleWhere((entry) => entry.value.contains("P2WSH"))
          .key;
      final record = _record(wallet, p2wsh);
      expect(record.isLegacyDerivation, isFalse);
      expect(_addressAtPath(wallet.derivationPathFor(record), SegwitAddresType.p2wsh), p2wsh);
    });

    test("give a withdrawal to on-chain a standard BIP84 address", () async {
      final ElectrumWallet wallet = await _open(_preV610(_bip86));

      expect(wallet.walletAddresses.unusedSegwitAddress, _address("$_bip84/0", 0));
    });

    test("are checked once: a record checked before isn't derived again", () async {
      final wallet = await _open([
        _saved(
          _address("$_bip86/0", 3),
          index: 3,
          isHidden: false,
          isLegacyDerivation: false,
          isDerivationChecked: true,
        ),
      ]);

      expect(_record(wallet, _address("$_bip86/0", 3)).isLegacyDerivation, isFalse);
    });

    test("stay fixed after the wallet is saved and opened again", () async {
      final first = await _open(_preV610(_bip86));
      final saved = [
        for (final record in json.decode(first.toJSON())["addresses"] as List)
          BitcoinAddressRecord.fromJSON(record as String, network: _network),
      ];
      expect(
        saved.where((record) => record.type == SegwitAddresType.p2wpkh),
        everyElement(isA<BitcoinAddressRecord>().having((r) => r.isDerivationChecked, "", isTrue)),
      );

      final reopened = await _open(saved);

      expect(
        reopened.walletAddresses.allAddresses.length,
        first.walletAddresses.allAddresses.length,
      );
      for (final record in reopened.walletAddresses.allAddresses) {
        final before = _record(first, record.address);
        expect(record.isLegacyDerivation, before.isLegacyDerivation, reason: record.address);
        expect(record.isHidden, before.isHidden, reason: record.address);
        expect(record.isDerivationChecked, before.isDerivationChecked, reason: record.address);
        expect(_signsFor(reopened, record), isTrue, reason: record.address);
        if (record.type == SegwitAddresType.p2wpkh) {
          expect(record.isDerivationChecked, isTrue, reason: record.address);
        }
      }
    });

    test("a wallet restored on this version starts with every record checked", () async {
      final wallet = await _open([]);

      expect(wallet.walletAddresses.allAddresses, isNotEmpty);
      for (final record in wallet.walletAddresses.allAddresses) {
        expect(record.isDerivationChecked, isTrue, reason: record.address);
        expect(_signsFor(wallet, record), isTrue, reason: record.address);
      }
    });
  });

  group("on open, nothing changes where the legacy keys are the standard ones", () {
    final cases = <String, Future<_Wallet> Function(List<BitcoinAddressRecord>)>{
      "BIP84 seed": (records) => _open(records, path: _bip84),
      "Electrum seed": (records) =>
          _open(records, path: _electrum, derivationType: DerivationType.electrum),
      "hardware wallet": (records) =>
          _open(records, path: _bip84, hardwareWalletType: HardwareWalletType.ledger),
      "watch-only wallet": (records) => _open(records, path: _bip84, watchOnly: true),
    };

    for (final entry in cases.entries) {
      test(entry.key, () async {
        final path = entry.key == "Electrum seed" ? _electrum : _bip84;
        final old = _preV610(path, types: [SegwitAddresType.p2wpkh]);
        final wallet = await entry.value(old);

        for (final saved in old) {
          final record = _record(wallet, saved.address);
          expect(record.isLegacyDerivation, isFalse, reason: record.address);
          expect(record.isHidden, saved.isHidden, reason: record.address);
          expect(record.isDerivationChecked, isTrue, reason: record.address);
          expect(_signsFor(wallet, record), isTrue, reason: record.address);
        }
      });
    }
  });

  group("change", () {
    test("with no Taproot input is standard P2WPKH, never an old record of the BIP86 path",
        () async {
      final wallet = await _open(_preV610(_bip86));

      for (var i = 0; i < 40; i++) {
        final change = await wallet.walletAddresses.getChangeAddress();
        expect(change.type, SegwitAddresType.p2wpkh);
        expect(change.isLegacyDerivation, isFalse);
        expect(_indexOn("$_bip84/1", change.address), change.index, reason: change.address);
      }
    });

    test("with a Taproot input is Taproot, on the BIP86 change branch", () async {
      final wallet = await _open([], path: _bip84);

      final first = await wallet.walletAddresses.getChangeAddress(spendsTaproot: true);
      final second = await wallet.walletAddresses.getChangeAddress(spendsTaproot: true);

      for (final change in [first, second]) {
        expect(change.type, SegwitAddresType.p2tr);
        expect(change.isHidden, isTrue);
        expect(_indexOn("$_bip86/1", change.address, SegwitAddresType.p2tr), change.index);
        expect(_signsFor(wallet, change), isTrue);
      }
      expect([first.index, second.index], [0, 1]);
    });

    test("with a Taproot input on a BIP84 wallet skips old Taproot records of the BIP84 path",
        () async {
      final wallet = await _open(_preV610(_bip84), path: _bip84);
      expect(
        wallet.walletAddresses.allAddresses.where(
          (record) =>
              record.type == SegwitAddresType.p2tr &&
              record.isLegacyDerivation &&
              _indexOn("$_bip84/1", record.address, SegwitAddresType.p2tr) != null,
        ),
        hasLength(17),
      );

      for (var i = 0; i < 20; i++) {
        final change = await wallet.walletAddresses.getChangeAddress(spendsTaproot: true);
        expect(change.isLegacyDerivation, isFalse);
        expect(_indexOn("$_bip86/1", change.address, SegwitAddresType.p2tr), change.index);
      }
    });

    test("with a Taproot input and every Taproot change address used gets a new one", () async {
      final wallet = await _open([], path: _bip84);
      for (final record in wallet.walletAddresses.allAddresses) {
        if (record.type == SegwitAddresType.p2tr && record.isHidden) {
          record.setAsUsed();
        }
      }

      final change = await wallet.walletAddresses.getChangeAddress(spendsTaproot: true);

      expect(change.isUsed, isFalse);
      expect(change.index, 17);
      expect(change.address, _address("$_bip86/1", 17, SegwitAddresType.p2tr));
      expect(_signsFor(wallet, change), isTrue);
    });

    test(
        "on a non-P2WPKH receive page with every P2WPKH change address used is new P2WPKH "
        "change, not a RangeError", () async {
      final wallet = await _open(_preV610(_bip86), addressPageType: SegwitAddresType.p2tr);
      expect(wallet.walletAddresses.addressPageType, SegwitAddresType.p2tr);
      for (final record in wallet.walletAddresses.allAddresses) {
        if (record.type == SegwitAddresType.p2wpkh && record.isHidden) {
          record.setAsUsed();
        }
      }

      final change = await wallet.walletAddresses.getChangeAddress();

      expect(change.type, SegwitAddresType.p2wpkh);
      expect(change.isUsed, isFalse);
      expect(change.address, _address("$_bip84/1", 17));
    });

    final p2wpkhOnly = <String, (String, Future<_Wallet> Function())>{
      "a hardware wallet": (
        "$_bip84/1",
        () => _open([], path: _bip84, hardwareWalletType: HardwareWalletType.ledger),
      ),
      "a watch-only wallet": ("$_bip84/1", () => _open([], path: _bip84, watchOnly: true)),
      "a second account": ("$_bip84Account1/1", () => _open([], currentAccountIndex: 1)),
      "a BIP86-path wallet saved before v6.1.0": ("$_bip84/1", () => _open(_preV610(_bip86))),
      "a BIP86-path wallet restored on this version": ("$_bip84/1", () => _open([])),
      "an Electrum seed": (
        "$_electrum/1",
        () => _open(_preV610(_electrum), path: _electrum, derivationType: DerivationType.electrum),
      ),
    };
    for (final entry in p2wpkhOnly.entries) {
      test("with a Taproot input stays P2WPKH on ${entry.key}", () async {
        final (chain, open) = entry.value;
        final wallet = await open();

        final change = await wallet.walletAddresses.getChangeAddress(spendsTaproot: true);

        expect(change.type, SegwitAddresType.p2wpkh);
        expect(_indexOn(chain, change.address), change.index, reason: change.address);
      });
    }
  });

  group("send from a BIP86 wallet saved before v6.1.0: Taproot coins, old P2WPKH change", () {
    late _Wallet wallet;
    late List<_Coin> coins;
    late _Coin taproot0;
    late _Coin taproot1;

    setUp(() async {
      wallet = await _open(_preV610(_bip86));
      taproot0 = _Coin(_address("$_bip86/0", 0, SegwitAddresType.p2tr), 100000);
      taproot1 = _Coin(_address("$_bip86/0", 1, SegwitAddresType.p2tr), 80000);
      coins = [
        taproot0,
        taproot1,
        _Coin(_address("$_bip86/1", 0), 114275),
        _Coin(_address("$_bip86/1", 1), 58576),
        _Coin(_address("$_bip86/1", 2), 32836),
      ];
      _fund(wallet, coins);
    });

    test("spending every coin signs every input and puts the change on the standard P2WPKH branch",
        () async {
      final pending = await _send(wallet, amount: 360000);

      final spent = _expectValidSignatures(pending, coins);
      expect(spent.toSet(), coins.toSet());
      final change = _changeOf(pending);
      expect(_indexOn("$_bip84/1", change), isNotNull);
      expect(_record(wallet, change).isHidden, isTrue);
    });

    test("send max signs every input and has no change", () async {
      final pending = await _send(wallet);

      expect(_expectValidSignatures(pending, coins).toSet(), coins.toSet());
      expect(_outputAddresses(pending), [_destination]);
    });

    test("only P2WPKH coins in Coin Control: P2WPKH change on the standard branch", () async {
      _unspent(wallet, taproot0).isFrozen = true;
      _unspent(wallet, taproot1).isSending = false;

      final pending = await _send(wallet, amount: 150000);

      final spent = _expectValidSignatures(pending, coins);
      expect(spent, isNot(contains(taproot0)));
      expect(spent, isNot(contains(taproot1)));
      expect(_indexOn("$_bip84/1", _changeOf(pending)), isNotNull);
    });

    test("a coin the wallet would sign with another key stops the send before it's signed",
        () async {
      final misKeyed = await _open([
        ..._preV610(_bip86),
        _saved(_foreignAddress, index: 40, isHidden: false),
      ]);
      final foreign = _Coin(_foreignAddress, 70000);
      _fund(misKeyed, [...coins, foreign]);

      await expectLater(
        _send(misKeyed),
        throwsA(
          isA<BitcoinTransactionInputKeyMismatchException>()
              .having((e) => e.addresses, "addresses", [_foreignAddress]),
        ),
      );

      _unspent(misKeyed, foreign).isSending = false;
      final pending = await _send(misKeyed);
      expect(_expectValidSignatures(pending, coins).toSet(), coins.toSet());
    });
  });

  group("send from other wallets", () {
    test("BIP84: an old Taproot coin of the BIP84 path signs, and the change is BIP86 Taproot",
        () async {
      final wallet = await _open(_preV610(_bip84), path: _bip84);
      final coins = [
        _Coin(_address("$_bip84/0", 0, SegwitAddresType.p2tr), 100000),
        _Coin(_address("$_bip84/0", 1), 50000),
      ];
      _fund(wallet, coins);

      final pending = await _send(wallet, amount: 120000);

      expect(_expectValidSignatures(pending, coins).toSet(), coins.toSet());
      expect(_indexOn("$_bip86/1", _changeOf(pending), SegwitAddresType.p2tr), isNotNull);
    });

    test("Electrum: a Taproot send gets P2WPKH change, as every type shares the wallet's chain",
        () async {
      final wallet = await _open(
        _preV610(_electrum),
        path: _electrum,
        derivationType: DerivationType.electrum,
      );
      final coins = [
        _Coin(_address("$_electrum/0", 0, SegwitAddresType.p2tr), 100000),
        _Coin(_address("$_electrum/0", 1), 50000),
      ];
      _fund(wallet, coins);

      final pending = await _send(wallet, amount: 120000);

      expect(_expectValidSignatures(pending, coins).toSet(), coins.toSet());
      expect(_indexOn("$_electrum/1", _changeOf(pending)), isNotNull);
    });

    for (final signer in _airGappedSigners) {
      Set<String> spentBy(PendingBitcoinTransaction pending) =>
          {for (final utxo in pending.utxos) utxo.utxo.txHash};

      test("${signer.label}: send max over a coin of every address type builds the unsigned PSBT",
          () async {
        final wallet = await _open([], path: _bip84, hardwareWalletType: signer);
        final coins = [
          for (final type in [
            SegwitAddresType.p2wpkh,
            P2pkhAddressType.p2pkh,
            P2shAddressType.p2wpkhInP2sh,
            SegwitAddresType.p2tr,
            SegwitAddresType.p2wsh,
          ])
            for (final branch in [0, 1]) _Coin(_address("$_bip84/$branch", 0, type), 50000),
        ];
        _fund(wallet, coins);
        wallet.electrumClient = _ParentsServer(coins);

        final pending = await _send(wallet);

        expect(pending.isViewOnly, isTrue);
        expect(pending.unsignedPsbt, isNotNull);
        expect(spentBy(pending), {for (final coin in coins) coin.hash});
      });

      test("${signer.label}: a coin its xpub doesn't derive stops the send before the PSBT",
          () async {
        final wallet = await _open(
          [_saved(_foreignAddress, index: 40, isHidden: false)],
          path: _bip84,
          hardwareWalletType: signer,
        );
        final coins = [
          _Coin(_address("$_bip84/0", 0), 50000),
          _Coin(_address("$_bip84/1", 0), 30000),
        ];
        final foreign = _Coin(_foreignAddress, 20000);
        _fund(wallet, [...coins, foreign]);
        final server = _ParentsServer([...coins, foreign]);
        wallet.electrumClient = server;

        await expectLater(
          _send(wallet),
          throwsA(
            isA<BitcoinTransactionInputKeyMismatchException>()
                .having((e) => e.addresses, "addresses", [_foreignAddress]),
          ),
        );
        expect(server.requested, isEmpty);

        _unspent(wallet, foreign).isSending = false;
        expect(spentBy(await _send(wallet)), {for (final coin in coins) coin.hash});
      });
    }
  });

  group("replace by fee", () {
    test("adding a coin to a Taproot send signs every input and adds Taproot change", () async {
      final wallet = await _open(_preV610(_bip84), path: _bip84);
      final taproot = _Coin(_address("$_bip84/0", 0, SegwitAddresType.p2tr), 100000);
      final added = _Coin(_address("$_bip84/1", 0), 114275);
      _fund(wallet, [taproot, added]);
      _unspent(wallet, added).isSending = false;
      final original = await _send(wallet);
      _broadcast(wallet, original, [taproot, added]);
      _fund(wallet, [added]);

      final replacement = await wallet.replaceByFee(original.id, _bumped(original));

      final spent = _expectValidSignatures(replacement, [taproot, added]);
      expect(spent.toSet(), {taproot, added});
      expect(_indexOn("$_bip86/1", _changeOf(replacement), SegwitAddresType.p2tr), isNotNull);
    });

    test("adding an old P2WPKH coin to a BIP86 wallet's Taproot send adds standard P2WPKH change",
        () async {
      final wallet = await _open(_preV610(_bip86));
      final taproot = _Coin(_address("$_bip86/0", 0, SegwitAddresType.p2tr), 100000);
      final oldChange = _Coin(_address("$_bip86/1", 0), 114275);
      _fund(wallet, [taproot, oldChange]);
      _unspent(wallet, oldChange).isSending = false;
      final original = await _send(wallet);
      _broadcast(wallet, original, [taproot, oldChange]);
      _fund(wallet, [oldChange]);

      final replacement = await wallet.replaceByFee(original.id, _bumped(original));

      final spent = _expectValidSignatures(replacement, [taproot, oldChange]);
      expect(spent.toSet(), {taproot, oldChange});
      expect(_indexOn("$_bip84/1", _changeOf(replacement)), isNotNull);
    });

    test("adding a P2WPKH coin to a P2WPKH send adds standard P2WPKH change", () async {
      final wallet = await _open(_preV610(_bip86));
      final first = _Coin(_address("$_bip84/0", 0), 100000);
      final second = _Coin(_address("$_bip84/0", 1), 50000);
      _fund(wallet, [first, second]);
      _unspent(wallet, second).isSending = false;
      final original = await _send(wallet);
      _broadcast(wallet, original, [first, second]);
      _fund(wallet, [second]);

      final replacement = await wallet.replaceByFee(original.id, _bumped(original));

      expect(_expectValidSignatures(replacement, [first, second]).toSet(), {first, second});
      expect(_indexOn("$_bip84/1", _changeOf(replacement)), isNotNull);
    });

    test("adding a coin the wallet would sign with another key throws", () async {
      final wallet = await _open([
        ..._preV610(_bip86),
        _saved(_foreignAddress, index: 40, isHidden: false),
      ]);
      final taproot = _Coin(_address("$_bip86/0", 0, SegwitAddresType.p2tr), 100000);
      final foreign = _Coin(_foreignAddress, 70000);
      _fund(wallet, [taproot, foreign]);
      _unspent(wallet, foreign).isSending = false;
      final original = await _send(wallet);
      _broadcast(wallet, original, [taproot, foreign]);
      _fund(wallet, [foreign]);

      await expectLater(
        wallet.replaceByFee(original.id, _bumped(original)),
        throwsA(isA<BitcoinTransactionInputKeyMismatchException>()),
      );
    });
  });

  test("payjoin signs every coin with the key of its own address", () async {
    final wallet = await _open(_preV610(_bip86));
    final coins = [
      _Coin(_address("$_bip86/1", 0), 114275),
      _Coin(_address("$_bip86/0", 0, SegwitAddresType.p2tr), 100000),
      _Coin(_address("$_bip84/0", 0), 50000),
    ];
    _fund(wallet, coins);

    final utxos = wallet.getUtxoWithPrivateKeys();

    expect(utxos, hasLength(coins.length));
    for (final utxo in utxos) {
      final address = utxo.ownerDetails.address.toAddress(_network);
      expect(
        _addressOf(utxo.privateKey.getPublic(), utxo.utxo.scriptType),
        address,
        reason: address,
      );
    }
  });

  group("the path shown for every address derives that address", () {
    const allTypes = [
      SegwitAddresType.p2wpkh,
      SegwitAddresType.p2tr,
      SegwitAddresType.p2wsh,
      P2pkhAddressType.p2pkh,
      P2shAddressType.p2wpkhInP2sh,
    ];
    final wallets = <String, Future<_Wallet> Function()>{
      "BIP86 seed opened from before v6.1.0": () => _open(_preV610(_bip86, types: allTypes)),
      "BIP84 seed": () => _open(_preV610(_bip84, types: allTypes), path: _bip84),
      "BIP84 seed saved with its receive branch in the path": () =>
          _open(_preV610(_bip84, types: allTypes), path: "$_bip84/0"),
      "BIP39 seed saved with an empty path": () => _open(_preV610("m", types: allTypes), path: ""),
      "Electrum seed": () => _open(
            _preV610(_electrum, types: allTypes),
            path: _electrum,
            derivationType: DerivationType.electrum,
          ),
      "second account": () => _open([], currentAccountIndex: 1),
      "hardware wallet": () =>
          _open([], path: _bip84, hardwareWalletType: HardwareWalletType.ledger),
    };

    for (final entry in wallets.entries) {
      test(entry.key, () async {
        final wallet = await entry.value();

        for (final record in wallet.walletAddresses.allAddresses) {
          final path = wallet.derivationPathFor(record);
          expect(path, startsWith("m/"), reason: record.address);
          expect(_addressAtPath(path, record.type), record.address, reason: path);
        }
      });
    }
  });

  group("a watch-only wallet of a BIP84 xpub shows each P2WPKH address on that xpub's path", () {
    final savedPaths = {DerivationType.bip39: _bip84, DerivationType.electrum: _electrum};

    for (final saved in savedPaths.entries) {
      for (final signer in <HardwareWalletType?>[null, ..._airGappedSigners]) {
        test("${signer?.label ?? "xpub"}, saved with the ${saved.key.name} default", () async {
          final wallet = await _open(
            [],
            path: saved.value,
            xpubPath: _bip84,
            derivationType: saved.key,
            hardwareWalletType: signer,
            watchOnly: true,
          );
          final records = wallet.walletAddresses.allAddresses
              .where((record) => record.type == SegwitAddresType.p2wpkh);

          expect(records, isNotEmpty);
          for (final record in records) {
            final path = wallet.derivationPathFor(record);
            expect(_addressAtPath(path, record.type), record.address, reason: path);
          }
        });
      }
    }
  });

  group("Litecoin wallet on Bitcoin's coin type", () {
    const network = LitecoinNetwork.mainnet;

    String litecoinAddress(String chain, int index) =>
        _addressOf(_key(chain, index), SegwitAddresType.p2wpkh, network: network);

    String strangerAddress(int index) => _addressOf(
          ECPublic.fromBip32(
            (_stranger.derivePath("$_bip84Litecoin/0/$index") as Bip32Slip10Secp256k1).publicKey,
          ),
          SegwitAddresType.p2wpkh,
          network: network,
        );

    /// The P2WPKH addresses a wallet older than v6.1.0 derived from its own path [path].
    List<BitcoinAddressRecord> savedOn(String path) => [
          for (final isHidden in [false, true])
            for (var index = 0; index < (isHidden ? 17 : 22); index++)
              _saved(
                litecoinAddress("$path/${isHidden ? 1 : 0}", index),
                index: index,
                isHidden: isHidden,
                network: network,
              ),
        ];

    Future<(LitecoinWalletAddresses, ElectrumAccounts)> openLitecoin({
      bool mwebEnabled = false,
      BitcoinAddressType? addressPageType,
      List<BitcoinAddressRecord> extra = const [],
    }) async {
      final accounts = ElectrumAccounts(
        primaryTypes: LITECOIN_ADDRESS_TYPES,
        currency: CryptoCurrency.ltc,
        accountHd: _master.derivePath(_bip84) as Bip32Slip10Secp256k1,
        masterHd: _master,
        coinType: 2,
      )..getOrCreate(0);
      final addresses = LitecoinWalletAddresses(
        _walletInfo(WalletType.litecoin, addressPageType: addressPageType),
        accounts: accounts,
        network: network,
        isHardwareWallet: false,
        mwebHd: null,
        mwebEnabled: mwebEnabled,
        scanSecretOverride: null,
        spendPubkeyOverride: null,
        initialAddresses: [...savedOn(_bip84), ...extra],
      );
      await addresses.init();
      return (addresses, accounts);
    }

    test("relabels its old records and keeps them out of change", () async {
      final (addresses, accounts) = await openLitecoin();

      for (final record in addresses.allAddresses.where((r) => r.isLegacyDerivation)) {
        final hd = accounts.hdFor(
          accountIndex: 0,
          type: SegwitAddresType.p2wpkh,
          isChange: record.isHidden,
          isLegacy: true,
        )!;
        expect(litecoinAddress("$_bip84/${record.isHidden ? 1 : 0}", record.index), record.address);
        expect(
          _addressOf(
            ECPublic.fromBip32(hd.childKey(Bip32KeyIndex(record.index)).publicKey),
            SegwitAddresType.p2wpkh,
            network: network,
          ),
          record.address,
        );
      }
      expect(addresses.allAddresses.where((r) => r.isLegacyDerivation), hasLength(39));

      for (var i = 0; i < 20; i++) {
        final change = await addresses.getChangeAddress(spendsTaproot: true);
        expect(change.type, SegwitAddresType.p2wpkh);
        expect(change.isLegacyDerivation, isFalse);
        expect(change.address, litecoinAddress("$_bip84Litecoin/1", change.index));
      }
    });

    test("an MWEB send still gets MWEB change", () async {
      final (addresses, _) = await openLitecoin(mwebEnabled: true);
      addresses.mwebAddrs
        ..clear()
        ..add("mweb_change")
        ..addAll([for (var i = 0; i < 30; i++) "mweb_receive_$i"]);
      final mwebCoin = BitcoinUnspent(
        BitcoinAddressRecord(
          "ltcmweb1-placeholder",
          index: 1,
          type: SegwitAddresType.mweb,
          network: null,
        ),
        "00" * 32,
        100000,
        0,
      );

      final change = await addresses.getChangeAddress(
        inputs: [mwebCoin],
        outputs: [
          BitcoinOutput(
            address: RegexUtils.addressTypeFromStr(litecoinAddress(_bip84Litecoin, 0), network),
            value: BigInt.from(50000),
          ),
        ],
        spendsTaproot: true,
      );

      expect(change.type, SegwitAddresType.mweb);
      expect(change.address, "mweb_change");
    });

    const mwebAddress = "ltcmweb1-placeholder";

    BitcoinAddressRecord mwebRecord() => BitcoinAddressRecord(
          mwebAddress,
          index: 0,
          type: SegwitAddresType.mweb,
          network: network,
        );

    test("Buy and swaps from the MWEB page get an address on Litecoin's path", () async {
      final (addresses, _) = await openLitecoin(
        mwebEnabled: true,
        addressPageType: SegwitAddresType.mweb,
        extra: [mwebRecord()],
      );

      expect(addresses.address, mwebAddress);
      expect(addresses.addressForExchange, litecoinAddress("$_bip84Litecoin/0", 0));
      expect(addresses.addressForBuy, litecoinAddress("$_bip84Litecoin/0", 0));
    });

    test("the address book's P2WPKH address stays on Litecoin's path once sync extends the old one",
        () async {
      final (addresses, _) = await openLitecoin(extra: [mwebRecord()]);
      final discovered = await addresses.discoverAddressesBatch(
        [
          for (final record in addresses.allAddresses)
            if (record.type == SegwitAddresType.p2wpkh &&
                record.isLegacyDerivation &&
                !record.isHidden)
              record,
        ],
        false,
        (_) async => <String>{},
        isLegacyDerivation: true,
      );
      expect(discovered.first.address, litecoinAddress("$_bip84/0", 22));

      await addresses.updateAddressesInBox();

      final p2wpkhEntries =
          addresses.addressesMap.entries.where((entry) => entry.value.contains("P2WPKH"));
      expect(p2wpkhEntries, isNotEmpty);
      for (final entry in p2wpkhEntries) {
        final record = addresses.allAddresses.firstWhere((r) => r.address == entry.key);
        expect(entry.key, litecoinAddress("$_bip84Litecoin/0", record.index));
      }
    });

    test("a withdrawal to on-chain gets an address on Litecoin's path", () async {
      final (addresses, _) = await openLitecoin(extra: [mwebRecord()]);

      expect(addresses.unusedSegwitAddress, litecoinAddress("$_bip84Litecoin/0", 0));
    });

    group("send", () {
      final destination = strangerAddress(0);

      Future<_LitecoinWallet> open(
        String path, {
        List<BitcoinAddressRecord> extra = const [],
      }) async {
        final wallet = _LitecoinWallet(path: path, addresses: [...savedOn(path), ...extra])
          ..currentChainTip = 900000;
        await wallet.walletAddresses.init();
        return wallet;
      }

      Future<PendingBitcoinTransaction> send(_LitecoinWallet wallet, {int? amount}) =>
          _send(wallet, amount: amount, to: destination, currency: CryptoCurrency.ltc);

      for (final path in [_bip84, _bip84Litecoin]) {
        test("from $path signs every coin and puts the change on Litecoin's path", () async {
          final wallet = await open(path);
          final coins = [
            _Coin(litecoinAddress("$path/0", 0), 100000, network: network),
            _Coin(litecoinAddress("$path/1", 1), 80000, network: network),
          ];
          _fund(wallet, coins);

          final pending = await send(wallet, amount: 150000);

          expect(_expectValidSignatures(pending, coins, network: network).toSet(), coins.toSet());
          final change = _changeOf(pending, network: network, destination: destination);
          expect(change, litecoinAddress("$_bip84Litecoin/1", _record(wallet, change).index));
        });
      }

      test("a coin the wallet would sign with another key stops the send before it's signed",
          () async {
        final foreignAddress = strangerAddress(5);
        final wallet = await open(
          _bip84,
          extra: [_saved(foreignAddress, index: 40, isHidden: false, network: network)],
        );
        final coins = [_Coin(litecoinAddress("$_bip84/0", 0), 100000, network: network)];
        final foreign = _Coin(foreignAddress, 70000, network: network);
        _fund(wallet, [...coins, foreign]);

        await expectLater(
          send(wallet),
          throwsA(
            isA<BitcoinTransactionInputKeyMismatchException>()
                .having((e) => e.addresses, "addresses", [foreignAddress]),
          ),
        );

        _unspent(wallet, foreign).isSending = false;
        final pending = await send(wallet);
        expect(_expectValidSignatures(pending, coins, network: network).toSet(), coins.toSet());
      });
    });
  });
}
