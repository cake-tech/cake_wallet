import "dart:async";
import "dart:io";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_wallet.dart";
import "package:cw_bitcoin/bitcoin_wallet_addresses.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_transaction_history.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/payjoin/manager.dart";
import "package:cw_core/coin_control/frozen_coins_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/wallet_info.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:rxdart/rxdart.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

import "fixtures.dart";

Future<void> openTestDatabase() async {
  sqfliteFfiInit();
  db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db!.execute(
    "CREATE TABLE IF NOT EXISTS walletInfoAddress "
    "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
    "address TEXT)",
  );
}

class FakePathProviderPlatform extends PathProviderPlatform {
  FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

/// The app's real schema, for tests that need more than wallet addresses.
Future<void> openFullTestDatabase() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final root = Directory.systemTemp.createTempSync("cw_bitcoin_test_");
  PathProviderPlatform.instance = FakePathProviderPlatform(root.path);
  Directory("${root.path}/cake_wallet").createSync(recursive: true);
  await initDb();
}

class NoPayjoin implements PayjoinManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeFrozenCoinsStore implements FrozenCoinsStore {
  final Map<int, Map<String, bool>> _byWallet = {};

  @override
  Future<Set<String>> frozenIds(int walletInfoId) async =>
      (_byWallet[walletInfoId] ?? const <String, bool>{})
          .entries
          .where((entry) => entry.value)
          .map((entry) => entry.key)
          .toSet();

  @override
  Future<void> setFrozen(int walletInfoId, String id, bool frozen) async =>
      _byWallet.putIfAbsent(walletInfoId, () => {})[id] = frozen;

  @override
  Future<void> deleteWallet(int walletInfoId) async => _byWallet.remove(walletInfoId);
}

class InMemoryHistory extends ElectrumTransactionHistory {
  InMemoryHistory(WalletInfo walletInfo)
      : super(
          walletInfo: walletInfo,
          password: "",
          encryptionFileUtils: encryptionFileUtilsFor(false),
        );

  @override
  Future<void> save() async {}
}

ElectrumAccounts testBitcoinAccounts({
  List<BitcoinAddressType> primaryTypes = const [SegwitAddresType.p2wpkh],
  Bip32Slip10Secp256k1? accountHd,
}) =>
    ElectrumAccounts(
      primaryTypes: primaryTypes,
      currency: CryptoCurrency.btc,
      accountHd: accountHd ?? testHd("m/84'/0'/0'"),
      masterHd: testMaster,
      coinType: 0,
    )..getOrCreate(0);

class TestBitcoinAddresses extends BitcoinWalletAddresses {
  TestBitcoinAddresses(
    super.walletInfo, {
    required List<BitcoinAddressRecord> records,
    ElectrumAccounts? accounts,
    super.masterHd,
  }) : super(
          accounts: accounts ?? testBitcoinAccounts(),
          currentAccountIndex: 0,
          network: BitcoinNetwork.mainnet,
          isHardwareWallet: false,
          payjoinManager: NoPayjoin(),
          initialAddresses: records,
        );

  @override
  Future<void> saveAddressesInBox() async {}
}

ElectrumWallet testElectrumWallet({
  required WalletInfo walletInfo,
  ElectrumClient? client,
  Map<int, String>? accountLabels,
}) =>
    ElectrumWallet(
      password: "",
      walletInfo: walletInfo,
      derivationInfo: DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: "m/84'/0'/0'",
      ),
      network: BitcoinNetwork.mainnet,
      encryptionFileUtils: encryptionFileUtilsFor(false),
      seedBytes: testSeed,
      currency: CryptoCurrency.btc,
      electrumClient: client,
      accountLabels: accountLabels,
    );

BitcoinWallet testBitcoinWallet({
  required WalletInfo walletInfo,
  required ElectrumClient client,
}) =>
    BitcoinWallet(
      password: "",
      walletInfo: walletInfo,
      derivationInfo: DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: "m/84'/0'/0'",
      ),
      encryptionFileUtils: encryptionFileUtilsFor(false),
      seedBytes: testSeed,
    )..electrumClient = client;

class FakeElectrumClient extends ElectrumClient {
  final Map<String, BtcTransaction> transactions = {};
  final Map<String, List<String>> history = {};
  final Map<String, List<Map<String, dynamic>>> unspents = {};
  final Map<String, int> fetches = {};
  final Set<String> unspentRequests = {};
  int height = 800000;
  final Map<String, BehaviorSubject<Object>> subscriptions = {};

  /// While set, the next unspent request waits for it, then answers as the server did before.
  Completer<void>? unspentGate;

  void add(BtcTransaction tx) => transactions[tx.txId()] = tx;

  bool connected = false;

  @override
  bool get isConnected => connected;

  @override
  Future<List<Map<String, dynamic>>> getHistory(String scriptHash) async => [
        for (final txId in history[scriptHash] ?? const <String>[])
          {"tx_hash": txId, "height": height},
      ];

  @override
  Future<List<Map<String, dynamic>>?> getListUnspent(String scriptHash) async {
    unspentRequests.add(scriptHash);
    final answer = unspents[scriptHash] ?? [];
    final gate = unspentGate;
    if (gate != null) {
      unspentGate = null;
      await gate.future;
    }
    return answer;
  }

  @override
  BehaviorSubject<Object>? scripthashUpdate(String scripthash) =>
      subscriptions[scripthash] = BehaviorSubject<Object>();

  @override
  Future<Map<String, dynamic>> getBalance(String scriptHash, {bool throwOnError = false}) async => {
        "confirmed": (unspents[scriptHash] ?? const [])
            .fold<int>(0, (sum, coin) => sum + (coin["value"] as int)),
        "unconfirmed": 0,
      };

  @override
  Future<Map<String, dynamic>> getTransactionVerbose({required String hash}) async {
    fetches.update(hash, (count) => count + 1, ifAbsent: () => 1);
    final tx = transactions[hash];
    if (tx == null) {
      return {};
    }
    return {"hex": tx.toHex(), "time": 1700000000, "confirmations": 1};
  }

  @override
  Future<String> getTransactionHex({required String hash}) async => "";

  @override
  Future<int?> getCurrentBlockChainTip() async => height;

  @override
  Future<String> broadcastTransaction({
    required String transactionRaw,
    BasedUtxoNetwork? network,
    Function(int)? idCallback,
  }) async {
    final tx = BtcTransaction.fromRaw(transactionRaw);
    add(tx);
    return tx.txId();
  }
}

Future<void> waitFor(bool Function() done, [Duration max = const Duration(seconds: 5)]) async {
  final end = DateTime.now().add(max);
  while (!done() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
