// End to end: a payment to an address "new address" hands out is found when the seed is restored.
// Runs the real ElectrumWallet, BitcoinWalletAddresses and ElectrumClient against a local stand-in
// Electrum server. A sync is the discovery part of ElectrumWalletBase.startSync.
import "dart:convert";
import "dart:io";
import "dart:math";
import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_wallet_addresses.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/electrum_transaction_history.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/electrum_wallet_addresses.dart";
import "package:cw_bitcoin/payjoin/manager.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/node.dart";
import "package:cw_core/unspent_coins_info.dart";
import "package:cw_core/utils/bip39_seed.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_core/utils/tor/disabled.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:hive/hive.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

// The BIP84 test vector mnemonic (https://github.com/bitcoin/bips/blob/master/bip-0084.mediawiki).
const String _mnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon "
    "abandon abandon abandon about";
final Uint8List _seed = bip39MnemonicToSeed(_mnemonic);
final List<Bip32Slip10Secp256k1> _receiveHds = [
  for (final account in [0, 1])
    Bip32Slip10Secp256k1.fromSeed(_seed).derivePath("m/84'/0'/$account'/0") as Bip32Slip10Secp256k1,
];

String _receive(int index, {int account = 0}) => generateP2WPKHAddress(
      hd: _receiveHds[account],
      index: index,
      network: BitcoinNetwork.mainnet,
    );

String _scriptHash(String address) => BitcoinAddressRecord(
      address,
      index: 0,
      type: SegwitAddresType.p2wpkh,
      network: BitcoinNetwork.mainnet,
    ).getScriptHash(BitcoinNetwork.mainnet);

const int _paid = 7000;

/// A payment of [_paid] satoshis to [address] from an outside sender.
BtcTransaction _payment(String address) => BtcTransaction(
      inputs: [TxInput(txId: "22" * 32, txIndex: 0)],
      outputs: [
        TxOutput(
          amount: BigInt.from(_paid),
          scriptPubKey:
              RegexUtils.addressTypeFromStr(address, BitcoinNetwork.mainnet).toScriptPubKey(),
        ),
      ],
    );

class _NoPayjoin implements PayjoinManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoUnspentsBox implements Box<UnspentCoinsInfo> {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Keeps the transactions in memory, so that no test writes a wallet file.
class _UnsavedHistory extends ElectrumTransactionHistory {
  _UnsavedHistory(WalletInfo walletInfo)
      : super(
          walletInfo: walletInfo,
          password: "",
          encryptionFileUtils: encryptionFileUtilsFor(false),
        );

  @override
  Future<void> save() async {}
}

class _Wallet extends ElectrumWallet {
  _Wallet(WalletInfo walletInfo, ElectrumClient? client)
      : super(
          password: "",
          walletInfo: walletInfo,
          derivationInfo: DerivationInfo(
            derivationType: DerivationType.bip39,
            derivationPath: "m/84'/0'/0'",
          ),
          unspentCoinsInfo: _NoUnspentsBox(),
          network: BitcoinNetwork.mainnet,
          encryptionFileUtils: encryptionFileUtilsFor(false),
          seedBytes: _seed,
          mnemonic: _mnemonic,
          currency: CryptoCurrency.btc,
          electrumClient: client,
        );

  /// The receive addresses in the wallet file last saved while the restore wasn't marked done.
  int? savedWhileRestoring;

  @override
  Future<void> save() async {
    if (walletInfo.isRecovery) {
      savedWhileRestoring = nextIndexOf(_receiveBranch(this));
    }
  }
}

class _Addresses extends BitcoinWalletAddresses {
  _Addresses(super.walletInfo, ElectrumWallet wallet)
      : super(
          accounts: wallet.accounts,
          currentAccountIndex: wallet.currentAccountIndex,
          network: BitcoinNetwork.mainnet,
          masterHd: Bip32Slip10Secp256k1.fromSeed(_seed),
          isHardwareWallet: false,
          payjoinManager: _NoPayjoin(),
        );

  @override
  Future<void> saveAddressesInBox() async {}
}

/// A client that can be [isOffline], and that tells [onHistoryRequest] which script hashes it is
/// about to ask for.
class _FlakyClient extends ElectrumClient {
  bool isOffline = false;
  void Function(List<String> scriptHashes)? onHistoryRequest;

  @override
  bool get isConnected => !isOffline && super.isConnected;

  @override
  Future<List<Map<String, dynamic>>?> getHistory(String scriptHash) => Future.sync(() {
        onHistoryRequest?.call([scriptHash]);
        return super.getHistory(scriptHash);
      });

  @override
  Future<Map<String, List<Map<String, dynamic>>>> getBatchHistory(
    List<String> scriptHashes, {
    int timeout = 10000,
  }) =>
      Future.sync(() {
        onHistoryRequest?.call(scriptHashes);
        return super.getBatchHistory(scriptHashes, timeout: timeout);
      });
}

/// Electrum server stand-in: newline-delimited JSON-RPC, single and batch requests. The receive
/// addresses at [usedReceiveIndexes], and those of the second account at [usedOnSecondAccount],
/// each got one [_payment]. A request about a script hash in [busyFor] gets an error for an answer,
/// and one about a script hash in [garbledFor] a history that can't be read.
class _FakeNode {
  _FakeNode._(this._server, this._paymentByScriptHash, this._supportsBatch);

  final ServerSocket _server;
  final Map<String, BtcTransaction> _paymentByScriptHash;
  final bool _supportsBatch;
  final List<String> _historyRequests = [];
  Set<String> busyFor = {};
  Set<String> garbledFor = {};

  int historyRequestsFor(int receiveIndex) => _historyRequests
      .where((scriptHash) => scriptHash == _scriptHash(_receive(receiveIndex)))
      .length;

  String paymentTo(int receiveIndex) =>
      _paymentByScriptHash[_scriptHash(_receive(receiveIndex))]!.txId();

  static Future<_FakeNode> start(
    Set<int> usedReceiveIndexes, {
    required bool batch,
    Set<int> usedOnSecondAccount = const {},
  }) async {
    final _FakeNode node = _FakeNode._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      {
        for (final address in [
          ...usedReceiveIndexes.map(_receive),
          ...usedOnSecondAccount.map((index) => _receive(index, account: 1)),
        ])
          _scriptHash(address): _payment(address),
      },
      batch,
    );
    node._server.listen((c) {
      c.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen(
        (line) {
          final dynamic request = json.decode(line);
          if (request is List) {
            final List<Map<String, dynamic>> responses = [
              for (final r in request.cast<Map<String, dynamic>>())
                node._supportsBatch
                    ? node._reply(r)
                    // checkIfBatchSupported reads a result with an "error" key as "no batches".
                    : {
                        "jsonrpc": "2.0",
                        "result": {"error": "no batches"},
                        "id": r["id"],
                      },
            ];
            c.write("${json.encode(responses)}\n");
          } else if (request is Map<String, dynamic>) {
            c.write("${json.encode(node._reply(request))}\n");
          }
        },
        onDone: () => c.destroy(),
        onError: (_) {},
      );
    });
    return node;
  }

  Map<String, dynamic> _reply(Map<String, dynamic> request) => {
        "jsonrpc": "2.0",
        if (busyFor.contains((request["params"] as List<dynamic>?)?.firstOrNull))
          "error": {"code": -102, "message": "server busy - request timed out"}
        else
          "result": _answer(request),
        "id": request["id"],
      };

  Object? _answer(Map<String, dynamic> request) {
    final List<dynamic> params = (request["params"] as List<dynamic>?) ?? const [];
    switch (request["method"]) {
      case "server.version":
        return ["FakeElectrum 1.0", "1.4"];
      case "blockchain.headers.subscribe":
        return {"height": 800000, "hex": ""};
      case "blockchain.scripthash.get_history":
        final String scriptHash = params.first as String;
        _historyRequests.add(scriptHash);
        return [
          if (_paymentByScriptHash[scriptHash] case final payment?)
            {
              "tx_hash": payment.txId(),
              "height": garbledFor.contains(scriptHash) ? "?" : 799000,
            },
        ];
      case "blockchain.transaction.get":
        final String? hex = _paymentByScriptHash.values
            .where((payment) => payment.txId() == params.first)
            .firstOrNull
            ?.serialize();
        return hex != null && params.elementAtOrNull(1) == true
            ? {"hex": hex, "time": 1700000000, "confirmations": 1001}
            : hex;
      case "blockchain.scripthash.listunspent":
      case "blockchain.scripthash.get_mempool":
        return [];
      case "blockchain.scripthash.get_balance":
        return {"confirmed": 0, "unconfirmed": 0};
      default:
        return null;
    }
  }

  Future<void> close() => _server.close();
}

/// A wallet restored from [_mnemonic], connected to [node]. Without [looksBeyondGap] it finds what
/// a restore that stops at the gap finds.
Future<_Wallet> _restore(
  String name,
  _FakeNode node, {
  bool looksBeyondGap = true,
  ElectrumClient? client,
}) async {
  final WalletInfo walletInfo = WalletInfo.external(
    id: name,
    name: name,
    type: WalletType.bitcoin,
    isRecovery: looksBeyondGap,
    restoreHeight: 0,
    date: DateTime(2026),
    dirPath: "",
    path: "",
    address: "",
  );
  await db!.execute(
    "CREATE TABLE IF NOT EXISTS ${WalletInfo.tableName} (${WalletInfo.selfIdColumn} "
    "INTEGER PRIMARY KEY, ${walletInfo.toJson().keys.skip(1).join(", ")})",
  );
  final _Wallet wallet = _Wallet(walletInfo, client);
  wallet.transactionHistory = _UnsavedHistory(walletInfo);
  wallet.walletAddresses = _Addresses(walletInfo, wallet);
  await wallet.walletAddresses.init();

  await wallet.connectToNode(
    node: Node(uri: "127.0.0.1:${node._server.port}", type: WalletType.bitcoin, useSSL: false),
  );
  final DateTime end = DateTime.now().add(const Duration(seconds: 10));
  while (!wallet.electrumClient.isConnected && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(wallet.electrumClient.isConnected, isTrue);
  return wallet;
}

/// The address discovery part of ElectrumWalletBase.startSync.
Future<void> _sync(ElectrumWallet wallet) async {
  await wallet.subscribeForUpdates();
  await wallet.checkIfBatchSupported();
  await wallet.updateTransactions();
}

int _indexOf(ElectrumWallet wallet, String address) =>
    wallet.walletAddresses.allAddresses.firstWhere((record) => record.address == address).index;

List<BitcoinAddressRecord> _receiveBranch(ElectrumWallet wallet) => wallet.getAddressBranchByType(
      type: SegwitAddresType.p2wpkh,
      hidden: false,
      legacy: false,
    );

bool _found(ElectrumWallet wallet, int receiveIndex, {int account = 0}) =>
    wallet.walletAddresses.allAddresses.any(
      (record) => record.address == _receive(receiveIndex, account: account) && record.isUsed,
    );

Future<Object?> _savedIsRecovery(ElectrumWallet wallet) async => (await db!.query(
      WalletInfo.tableName,
      columns: ["isRecovery"],
      where: "id = ?",
      whereArgs: [wallet.walletInfo.id],
    ))
        .single["isRecovery"];

/// What the Receive page's rotate button does (WalletAddressListViewModel.rotateAddress).
Future<int> _tapNewAddress(ElectrumWallet wallet) async {
  final BaseBitcoinAddressRecord record = wallet.walletAddresses.generateNewAddress();
  await Future<void>.delayed(Duration.zero);
  wallet.walletAddresses.address = record.address;
  return _indexOf(wallet, wallet.walletAddresses.address);
}

class _Outcome {
  _Outcome({required this.onScreen, required this.handedOut, required this.farthestFound});

  final int onScreen;
  final List<int> handedOut;
  final bool farthestFound;
}

/// Restores a seed whose receive addresses at [usedIndexes] have history, syncs [syncs] times,
/// opens the Receive page and taps "new address" [taps] times. Then the farthest address handed
/// out gets paid and the seed is restored again by a wallet that stops at the gap, synced as on
/// three app starts.
Future<_Outcome> _restoreTapPayRestore({
  required Set<int> usedIndexes,
  required int syncs,
  required int taps,
  required bool batch,
}) async {
  final _FakeNode node = await _FakeNode.start(usedIndexes, batch: batch);
  final ElectrumWallet wallet = await _restore("restored", node);
  for (var i = 0; i < syncs; i++) {
    await _sync(wallet);
  }
  wallet.walletAddresses.address = wallet.walletAddresses.latestAddress;
  final int onScreen = _indexOf(wallet, wallet.walletAddresses.address);
  final List<int> handedOut = [for (var i = 0; i < taps; i++) await _tapNewAddress(wallet)];
  await wallet.close();
  await node.close();

  final int farthest = handedOut.reduce(max);
  final _FakeNode paidNode = await _FakeNode.start({...usedIndexes, farthest}, batch: batch);
  final ElectrumWallet restoredAgain =
      await _restore("restored again", paidNode, looksBeyondGap: false);
  for (var i = 0; i < 3; i++) {
    await _sync(restoredAgain);
  }
  final bool farthestFound = _found(restoredAgain, farthest);
  await restoredAgain.close();
  await paidNode.close();

  return _Outcome(onScreen: onScreen, handedOut: handedOut, farthestFound: farthestFound);
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute(
      "CREATE TABLE IF NOT EXISTS walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
    await db!.execute(
      "CREATE TABLE IF NOT EXISTS ${WalletInfoAccount.tableName} "
      "(walletInfoId INTEGER, accountIndex INTEGER, label TEXT)",
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CakeTor.instance = CakeTorDisabled();
  });

  test("the test wallet derives BIP84 addresses (test vector m/84'/0'/0'/0/0)", () {
    expect(_receive(0), "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu");
  });

  for (final batch in [true, false]) {
    final String server = batch ? "server with batches" : "server without batches";

    for (final (String wallet, Set<int> usedIndexes, int syncs, int onScreen) in [
      ("nothing received", <int>{}, 1, 0),
      ("receive/0 used", {0}, 2, 1),
      ("receive/0 and receive/22 used", {0, 22}, 1, 1),
      ("receive/0 and receive/20 used, synced twice", {0, 20}, 2, 1),
    ]) {
      test(
        "$server, $wallet: new address hands out the next two, and a restore finds a payment "
        "to the second",
        () async {
          final _Outcome outcome = await _restoreTapPayRestore(
            usedIndexes: usedIndexes,
            syncs: syncs,
            taps: 2,
            batch: batch,
          );

          expect(outcome.onScreen, onScreen);
          expect(outcome.handedOut, [onScreen + 1, onScreen + 2]);
          expect(outcome.farthestFound, isTrue);
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );
    }
  }

  test(
    "40 taps hand out receive/2 to 42 in order, each once, and a restore finds a payment to "
    "receive/42, the last address within 20 of receive/22",
    () async {
      final _Outcome outcome = await _restoreTapPayRestore(
        usedIndexes: {0, 22},
        syncs: 1,
        taps: 40,
        batch: true,
      );

      expect(outcome.handedOut, [
        for (var i = 2; i <= 22 + ElectrumWalletAddressesBase.gap; i++)
          if (i != 22) i,
      ]);
      expect(outcome.farthestFound, isTrue);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  group("a restore looks ${ElectrumWalletAddressesBase.restoreGap} addresses past the gap, once",
      () {
    for (final batch in [true, false]) {
      final String server = batch ? "server with batches" : "server without batches";

      test(
        "$server: finds payments to receive/70 and 150, which the gap from receive/0 misses",
        () async {
          final _FakeNode node = await _FakeNode.start({0, 70, 150}, batch: batch);
          final ElectrumWallet stopsAtGap =
              await _restore("stops at gap $batch", node, looksBeyondGap: false);
          final _Wallet wallet = await _restore("looks further $batch", node);

          await _sync(stopsAtGap);
          await _sync(wallet);

          expect(_found(stopsAtGap, 70), isFalse);
          expect(_found(wallet, 70), isTrue);
          expect(_found(wallet, 150), isTrue);
          expect(nextIndexOf(_receiveBranch(wallet)), 151);
          expect(wallet.savedWhileRestoring, 151);
          expect(wallet.walletInfo.isRecovery, isFalse);
          expect(await _savedIsRecovery(wallet), 0);

          await _sync(wallet);

          expect(nextIndexOf(_receiveBranch(wallet)), 151 + ElectrumWalletAddressesBase.gap);
          expect(node.historyRequestsFor(250), 1);
          await stopsAtGap.close();
          await wallet.close();
          await node.close();
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );

      test(
        "$server: looks again on the next sync when the node didn't answer",
        () async {
          final _FakeNode node = await _FakeNode.start({0, 70}, batch: batch);
          final _FlakyClient client = _FlakyClient();
          final ElectrumWallet wallet = await _restore("no answer $batch", node, client: client);

          client.onHistoryRequest = (scriptHashes) {
            if (scriptHashes.contains(_scriptHash(_receive(100)))) {
              throw StateError("no answer");
            }
          };
          await _sync(wallet);

          expect(wallet.walletInfo.isRecovery, isTrue);

          client.onHistoryRequest = null;
          await _sync(wallet);

          expect(_found(wallet, 70), isTrue);
          expect(wallet.walletInfo.isRecovery, isFalse);
          await wallet.close();
          await node.close();
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );

      test(
        "$server: looks again on the next sync when the node answered with an error",
        () async {
          final _FakeNode node = await _FakeNode.start({0, 70}, batch: batch);
          final ElectrumWallet wallet = await _restore("error $batch", node);

          node.busyFor = {_scriptHash(_receive(70))};
          await _sync(wallet);

          expect(_found(wallet, 70), isFalse);
          expect(wallet.walletInfo.isRecovery, isTrue);

          node.busyFor = {};
          await _sync(wallet);

          expect(_found(wallet, 70), isTrue);
          expect(wallet.walletInfo.isRecovery, isFalse);
          await wallet.close();
          await node.close();
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );

      test(
        "$server: looks again on the next sync when the node's answer couldn't be read",
        () async {
          final _FakeNode node = await _FakeNode.start({0, 70}, batch: batch);
          final ElectrumWallet wallet = await _restore("garbled $batch", node);

          node.garbledFor = {_scriptHash(_receive(70))};
          await _sync(wallet);

          expect(_found(wallet, 70), isFalse);
          expect(wallet.walletInfo.isRecovery, isTrue);

          node.garbledFor = {};
          await _sync(wallet);

          expect(_found(wallet, 70), isTrue);
          expect(wallet.walletInfo.isRecovery, isFalse);
          await wallet.close();
          await node.close();
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );

      test(
        "$server: a payment seen on a sync the node didn't fully answer keeps its amount",
        () async {
          final _FakeNode node = await _FakeNode.start({0, 70}, batch: batch);
          final ElectrumWallet wallet = await _restore("half answered $batch", node);

          node.busyFor = {_scriptHash(_receive(100))};
          await _sync(wallet);
          await wallet.resolveQueuedTransactionDetails();

          expect(wallet.walletInfo.isRecovery, isTrue);
          expect(wallet.transactionHistory.transactions[node.paymentTo(70)], isNull);

          node.busyFor = {};
          await _sync(wallet);
          await wallet.resolveQueuedTransactionDetails();

          expect(
            wallet.transactionHistory.transactions[node.paymentTo(70)]?.amount.amount,
            BigInt.from(_paid),
          );
          await wallet.close();
          await node.close();
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );
    }

    for (final outage in ["the whole sync", "one request"]) {
      test(
        "looks again on the next sync when the connection was down for $outage",
        () async {
          final _FakeNode node = await _FakeNode.start({0, 70}, batch: true);
          final _FlakyClient client = _FlakyClient();
          final ElectrumWallet wallet = await _restore("down for $outage", node, client: client);

          if (outage == "one request") {
            client.onHistoryRequest = (scriptHashes) =>
                client.isOffline = scriptHashes.contains(_scriptHash(_receive(100)));
          } else {
            client.isOffline = true;
          }
          await _sync(wallet);

          expect(wallet.walletInfo.isRecovery, isTrue);

          client
            ..onHistoryRequest = null
            ..isOffline = false;
          await _sync(wallet);

          expect(_found(wallet, 70), isTrue);
          expect(wallet.walletInfo.isRecovery, isFalse);
          await wallet.close();
          await node.close();
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );
    }

    test(
      "looks again when a second account is found after Accounts is switched on",
      () async {
        final _FakeNode node =
            await _FakeNode.start({0}, batch: true, usedOnSecondAccount: {0, 70});
        final ElectrumWallet wallet = await _restore("second account", node);

        await _sync(wallet);

        expect(wallet.walletInfo.isRecovery, isFalse);

        wallet.walletInfo.isMultiAccountsEnabled = true;
        node.busyFor = {_scriptHash(_receive(70, account: 1))};
        await _sync(wallet);

        expect(_found(wallet, 0, account: 1), isTrue);
        expect(await _savedIsRecovery(wallet), 1);

        node.busyFor = {};
        await _sync(wallet);

        expect(_found(wallet, 70, account: 1), isTrue);
        expect(wallet.walletInfo.isRecovery, isFalse);
        await wallet.close();
        await node.close();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
