import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_wallet_addresses.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/payjoin/manager.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/unspent_coins_info.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:hive/hive.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

const _txId = "payment";
final _master = Bip32Slip10Secp256k1.fromSeed(List<int>.generate(64, (i) => i));
final _receiveHd = _master.derivePath("m/84'/0'/0'/0") as Bip32Slip10Secp256k1;

class _NoPayjoin implements PayjoinManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoUnspentsBox implements Box<UnspentCoinsInfo> {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Addresses extends BitcoinWalletAddresses {
  _Addresses(super.walletInfo)
      : super(
          accounts: ElectrumAccounts(
            primaryTypes: [SegwitAddresType.p2wpkh],
            currency: CryptoCurrency.btc,
            accountHd: _master.derivePath("m/84'/0'/0'") as Bip32Slip10Secp256k1,
            masterHd: _master,
            coinType: 0,
          )..getOrCreate(0),
          currentAccountIndex: 0,
          network: BitcoinNetwork.mainnet,
          isHardwareWallet: false,
          payjoinManager: _NoPayjoin(),
          masterHd: _master,
          initialAddresses: [
            for (var i = 0; i < 40; i++)
              BitcoinAddressRecord(
                generateP2WPKHAddress(hd: _receiveHd, network: BitcoinNetwork.mainnet, index: i),
                index: i,
                type: SegwitAddresType.p2wpkh,
                network: BitcoinNetwork.mainnet,
              ),
          ],
        );

  @override
  Future<void> saveAddressesInBox() async {}
}

class _HistoryClient extends ElectrumClient {
  _HistoryClient(this.usedScriptHash);

  final String usedScriptHash;

  List<Map<String, dynamic>> _historyOf(String scriptHash) => [
        if (scriptHash == usedScriptHash) {"tx_hash": _txId, "height": 800000},
      ];

  @override
  Future<int?> getCurrentBlockChainTip() async => 800001;

  @override
  Future<List<Map<String, dynamic>>> getHistory(String scriptHash) async => _historyOf(scriptHash);

  @override
  Future<Map<String, List<Map<String, dynamic>>>> getBatchHistory(
    List<String> scriptHashes, {
    int timeout = 0,
  }) async =>
      {for (final scriptHash in scriptHashes) scriptHash: _historyOf(scriptHash)};
}

ElectrumTransactionInfo _record({required bool isResolved}) => ElectrumTransactionInfo(
      WalletType.bitcoin,
      id: _txId,
      height: 800000,
      amount: Money.fromInt(isResolved ? 100000 : 0, CryptoCurrency.btc),
      fee: isResolved ? Money.fromInt(1000, CryptoCurrency.btc) : null,
      direction: TransactionDirection.outgoing,
      isPending: false,
      date: DateTime(2024),
      confirmations: 2,
      accountIndex: 0,
      inputsOwnershipFullyResolved: isResolved,
    );

/// Another pass resolves the payment while this wallet's own fetch of it is running.
class _Wallet extends ElectrumWallet {
  _Wallet(WalletInfo walletInfo, {required this.shouldUseBatchFetching})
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
          seedBytes: Uint8List.fromList(List<int>.generate(64, (i) => i)),
          currency: CryptoCurrency.btc,
        );

  @override
  final bool shouldUseBatchFetching;

  int fetches = 0;

  ElectrumTransactionInfo _fetchWhileResolved() {
    fetches++;
    transactionHistory.addOne(_record(isResolved: true));
    return _record(isResolved: false);
  }

  @override
  Future<ElectrumTransactionInfo?> fetchTransactionInfo({
    required String hash,
    int? height,
    bool? retryOnFailure,
    bool forceResolveInputs = false,
  }) async =>
      _fetchWhileResolved();

  @override
  Future<Map<String, ElectrumTransactionInfo?>> fetchTransactionInfoBatch({
    required List<String> hashes,
    Map<String, int?>? heightsByHash,
    bool retryOnFailure = false,
    Duration retryDelay = Duration.zero,
    bool forceResolveInputs = false,
  }) async =>
      {for (final hash in hashes) hash: _fetchWhileResolved()};
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute(
      "CREATE TABLE walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
    SharedPreferences.setMockInitialValues({});
  });

  tearDownAll(() async {
    await db?.close();
    db = null;
  });

  for (final isBatch in [true, false]) {
    test("a sync fetch that ends late keeps the resolved fee (batch: $isBatch)", () async {
      final walletInfo = WalletInfo.external(
        id: "late_fetch_test",
        name: "late_fetch_test",
        type: WalletType.bitcoin,
        isRecovery: false,
        restoreHeight: 0,
        date: DateTime(2026),
        dirPath: "",
        path: "",
        address: "",
      );
      final wallet = _Wallet(walletInfo, shouldUseBatchFetching: isBatch)
        ..walletAddresses = _Addresses(walletInfo);
      final addresses = wallet.walletAddresses.allAddresses.toList();
      wallet.electrumClient = _HistoryClient(addresses.first.getScriptHash(wallet.network));

      final result = <String, ElectrumTransactionInfo>{};
      if (isBatch) {
        await wallet.fetchTransactionsForAddressTypeBatch(result, SegwitAddresType.p2wpkh);
      } else {
        await wallet.fetchTransactionsForAddressType(result, SegwitAddresType.p2wpkh);
      }

      expect(wallet.fetches, 1);
      final stored = wallet.transactionHistory.transactions[_txId]!;
      expect(stored.needsResolution, isFalse);
      expect(stored.fee, Money.fromInt(1000, CryptoCurrency.btc));
      expect(stored.amount, Money.fromInt(100000, CryptoCurrency.btc));
      expect(result[_txId], same(stored));
    });
  }
}
