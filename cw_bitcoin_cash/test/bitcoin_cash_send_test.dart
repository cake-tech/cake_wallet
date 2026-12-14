import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_transaction_credentials.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/exceptions.dart";
import "package:cw_bitcoin/pending_bitcoin_transaction.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/unspent_coins_info.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:hive/hive.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

const _network = BitcoinCashNetwork.mainnet;
const _path = "m/44'/145'/0'";

final _seed = Uint8List.fromList(List<int>.generate(64, (i) => i));
final _master = Bip32Slip10Secp256k1.fromSeed(_seed);
final _stranger = Bip32Slip10Secp256k1.fromSeed(List<int>.filled(64, 7));

String _address(Bip32Slip10Secp256k1 root, String chain, int index) => generateP2PKHAddress(
      hd: root.derivePath(chain) as Bip32Slip10Secp256k1,
      index: index,
      network: _network,
    );

final _destination = _address(_stranger, "$_path/0", 0);

/// An address from another seed, which the wallet's keys don't derive.
final _foreignAddress = _address(_stranger, "$_path/0", 5);

Script _script(String address) => RegexUtils.addressTypeFromStr(address, _network).toScriptPubKey();

/// Where the address paying to [script] sits among the first 60 addresses of [chain], if it does.
int? _indexOn(String chain, Script script) {
  for (var index = 0; index < 60; index++) {
    if (_script(_address(_master, chain, index)).toHex() == script.toHex()) {
      return index;
    }
  }
  return null;
}

/// A record as an existing wallet file gives it to the wallet.
BitcoinAddressRecord _saved(String address, {required int index, required bool isHidden}) =>
    BitcoinAddressRecord(
      address,
      index: index,
      isHidden: isHidden,
      isHiddenChecked: true,
      name: "",
      type: P2pkhAddressType.p2pkh,
      network: _network,
    );

class _NoBox<T> implements Box<T> {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A Bitcoin Cash wallet with its coins set by the test instead of a server.
class _Wallet extends BitcoinCashWallet {
  _Wallet(List<BitcoinAddressRecord> addresses)
      : super(
          password: "",
          walletInfo: WalletInfo.external(
            id: "bitcoin_cash_send_test",
            name: "bitcoin_cash_send_test",
            type: WalletType.bitcoinCash,
            isRecovery: false,
            restoreHeight: 0,
            date: DateTime(2026),
            dirPath: "",
            path: "",
            address: "",
          ),
          derivationInfo: DerivationInfo(
            derivationType: DerivationType.bip39,
            derivationPath: _path,
          ),
          unspentCoinsInfo: _NoBox<UnspentCoinsInfo>(),
          encryptionFileUtils: encryptionFileUtilsFor(false),
          seedBytes: _seed,
          initialAddresses: addresses,
          addressPageType: P2pkhAddressType.p2pkh,
        );

  @override
  Future<void> updateAllUnspents() async {}
}

/// Opens a wallet saved with 22 receive and 17 change addresses.
Future<_Wallet> _open({List<BitcoinAddressRecord> extra = const []}) async {
  final wallet = _Wallet([
    for (final isHidden in [false, true])
      for (var index = 0; index < (isHidden ? 17 : 22); index++)
        _saved(
          _address(_master, "$_path/${isHidden ? 1 : 0}", index),
          index: index,
          isHidden: isHidden,
        ),
    ...extra,
  ])
    ..currentChainTip = 900000;
  await wallet.walletAddresses.init();
  return wallet;
}

var _parentCount = 0;

/// A coin: the first output of a transaction paying [value] to [address].
class _Coin {
  _Coin(this.address, this.value)
      : parent = BtcTransaction(
          inputs: [
            TxInput(txId: (++_parentCount).toRadixString(16).padLeft(64, "0"), txIndex: 0),
          ],
          outputs: [TxOutput(amount: BigInt.from(value), scriptPubKey: _script(address))],
        );

  final String address;
  final int value;
  final BtcTransaction parent;

  String get hash => parent.txId();
}

void _fund(_Wallet wallet, List<_Coin> coins) {
  wallet.unspentCoins = [
    for (final coin in coins)
      BitcoinUnspent(
        wallet.walletAddresses.allAddresses.firstWhere((r) => r.address == coin.address)
          ..setAsUsed(),
        coin.hash,
        coin.value,
        0,
      )..confirmations = 6,
  ];
}

Future<PendingBitcoinTransaction> _send(_Wallet wallet, {int? amount}) async =>
    await wallet.createTransaction(
      BitcoinTransactionCredentials(
        [
          OutputInfo(
            address: _destination,
            sendAll: amount == null,
            isParsedAddress: false,
            cryptoAmount: Money.fromInt(amount ?? 0, CryptoCurrency.bch),
          ),
        ],
        priority: BitcoinCashTransactionPriority.medium,
        feeRate: 5,
      ),
    ) as PendingBitcoinTransaction;

/// Checks every input as a node does: the key pays to the script of the coin it spends, and the
/// signature is over the coin's script and amount with the fork id. Returns the coins spent.
List<_Coin> _expectValidSignatures(PendingBitcoinTransaction pending, List<_Coin> coins) {
  final inputs = BtcTransaction.fromRaw(pending.hex).inputs;
  final spent = [for (final input in inputs) coins.firstWhere((coin) => coin.hash == input.txId)];

  for (var i = 0; i < inputs.length; i++) {
    final reason = "input $i, ${spent[i].address}";
    final scriptSig = inputs[i].scriptSig.script;
    final signature = BytesUtils.fromHexString(scriptSig[0] as String);
    final key = ECPublic.fromHex(scriptSig[1] as String);
    final script = _script(spent[i].address);
    expect(key.toP2pkhAddress().toScriptPubKey().toHex(), script.toHex(), reason: reason);
    expect(signature.last, BitcoinOpCodeConst.SIGHASH_ALL | BitcoinOpCodeConst.SIGHASH_FORKED);

    final digest = BtcTransaction.fromRaw(pending.hex).getTransactionSegwitDigit(
      txInIndex: i,
      script: script,
      amount: BigInt.from(spent[i].value),
      sighash: signature.last,
    );
    expect(key.verifyTransaactionSignature(digest, signature), isTrue, reason: reason);
  }
  return spent;
}

List<Script> _outputScripts(PendingBitcoinTransaction pending) => [
      for (final output in BtcTransaction.fromRaw(pending.hex).outputs) output.scriptPubKey,
    ];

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

  group("Bitcoin Cash send", () {
    late _Wallet wallet;
    late List<_Coin> coins;

    setUp(() async {
      wallet = await _open();
      coins = [
        _Coin(_address(_master, "$_path/0", 0), 100000),
        _Coin(_address(_master, "$_path/0", 3), 80000),
        _Coin(_address(_master, "$_path/1", 0), 60000),
      ];
      _fund(wallet, coins);
    });

    test("signs coins of both branches, with change on the change branch", () async {
      final pending = await _send(wallet, amount: 200000);

      expect(_expectValidSignatures(pending, coins).toSet(), coins.toSet());
      final change = _outputScripts(pending)
          .singleWhere((script) => script.toHex() != _script(_destination).toHex());
      expect(_indexOn("$_path/1", change), isNotNull);
    });

    test("send max signs every coin and has no change", () async {
      final pending = await _send(wallet);

      expect(_expectValidSignatures(pending, coins).toSet(), coins.toSet());
      expect(
        _outputScripts(pending).map((script) => script.toHex()),
        [_script(_destination).toHex()],
      );
    });

    test("a coin the wallet would sign with another key stops the send before it's signed",
        () async {
      final misKeyed = await _open(extra: [_saved(_foreignAddress, index: 40, isHidden: false)]);
      final foreign = _Coin(_foreignAddress, 70000);
      _fund(misKeyed, [...coins, foreign]);

      await expectLater(
        _send(misKeyed),
        throwsA(
          isA<BitcoinTransactionInputKeyMismatchException>()
              .having((e) => e.addresses, "addresses", [_foreignAddress]),
        ),
      );

      misKeyed.unspentCoins.firstWhere((unspent) => unspent.hash == foreign.hash).isSending = false;
      final pending = await _send(misKeyed);
      expect(_expectValidSignatures(pending, coins).toSet(), coins.toSet());
    });
  });
}
