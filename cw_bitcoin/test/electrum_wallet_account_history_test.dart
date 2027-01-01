import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_transaction_credentials.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/bitcoin_wallet_addresses.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_derivations.dart";
import "package:cw_bitcoin/electrum_transaction_history.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/payjoin/manager.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/frozen_coins_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:cw_core/db/sqlite.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

const _network = BitcoinNetwork.mainnet;
const _height = 800000;

final _seed = Uint8List.fromList(List<int>.generate(64, (i) => i));
final _master = Bip32Slip10Secp256k1.fromSeed(_seed);

/// An unused address far past the gap limit, so a scan does not discover more addresses.
const _farIndex = 100;

BitcoinAddressRecord _record(int index, {int account = 0, bool isChange = false}) =>
    BitcoinAddressRecord(
      generateP2WPKHAddress(
        hd: _master.derivePath("m/84'/0'/$account'/${isChange ? 1 : 0}") as Bip32Slip10Secp256k1,
        network: _network,
        index: index,
      ),
      index: index,
      accountIndex: account,
      isHidden: isChange,
      type: SegwitAddresType.p2wpkh,
      network: _network,
    );

final _silentPaymentTweak = "01" * 32;
final _silentPaymentAddress =
    ECPrivate.fromHex(_master.derivePath(SILENT_PAYMENTS_SPEND_PATH).privateKey.toHex())
        .tweakAdd(BigintUtils.fromBytes(BytesUtils.fromHexString(_silentPaymentTweak)))
        .getPublic()
        .toTaprootAddress(tweak: false);

final _externalAddress =
    ECPrivate.fromBytes(List<int>.filled(32, 7)).getPublic().toP2wpkhAddress();

class _NoPayjoin implements PayjoinManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoFrozenCoins implements FrozenCoinsStore {
  @override
  Future<Set<String>> frozenIds(int walletInfoId) async => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _History extends ElectrumTransactionHistory {
  _History(WalletInfo walletInfo)
      : super(
          walletInfo: walletInfo,
          password: "",
          encryptionFileUtils: encryptionFileUtilsFor(false),
        );

  @override
  Future<void> save() async {}
}

class _Addresses extends BitcoinWalletAddresses {
  _Addresses(
    super.walletInfo, {
    required ElectrumAccounts accounts,
    required List<BitcoinAddressRecord> records,
  }) : super(
          accounts: accounts,
          currentAccountIndex: 0,
          network: _network,
          isHardwareWallet: false,
          payjoinManager: _NoPayjoin(),
          masterHd: _master,
          initialAddresses: records,
        );

  @override
  Future<void> saveAddressesInBox() async {}
}

class _FakeClient extends ElectrumClient {
  final Map<String, BtcTransaction> transactions = {};
  final Map<String, List<String>> history = {};
  final Map<String, List<Map<String, dynamic>>> unspents = {};
  final Map<String, int> fetches = {};

  void add(BtcTransaction tx) => transactions[tx.txId()] = tx;

  @override
  Future<List<Map<String, dynamic>>> getHistory(String scriptHash) async => [
        for (final txId in history[scriptHash] ?? const <String>[])
          {"tx_hash": txId, "height": _height},
      ];

  @override
  Future<List<Map<String, dynamic>>?> getListUnspent(
    String scriptHash, {
    String? tokenFilter,
  }) async =>
      unspents[scriptHash] ?? [];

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
  Future<int?> getCurrentBlockChainTip() async => _height;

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

ElectrumWallet _wallet(_FakeClient client, List<BitcoinAddressRecord> records) {
  final walletInfo = WalletInfo.external(
    id: "account_history_test",
    name: "account_history_test",
    type: WalletType.bitcoin,
    isRecovery: false,
    restoreHeight: 0,
    date: DateTime(2026),
    dirPath: "",
    path: "",
    address: "",
  );
  final wallet = ElectrumWallet(
    password: "",
    walletInfo: walletInfo,
    derivationInfo: DerivationInfo(
      derivationType: DerivationType.bip39,
      derivationPath: "m/84'/0'/0'",
    ),
    network: _network,
    encryptionFileUtils: encryptionFileUtilsFor(false),
    seedBytes: _seed,
    currency: CryptoCurrency.btc,
    electrumClient: client,
    accountLabels: {1: "Savings"},
  );
  return wallet
    ..transactionHistory = _History(walletInfo)
    ..walletAddresses = _Addresses(walletInfo, accounts: wallet.accounts, records: records);
}

BitcoinBaseAddress _parse(BitcoinAddressRecord record) =>
    RegexUtils.addressTypeFromStr(record.address, _network);

BtcTransaction _transaction(String inputTxId, Map<BitcoinBaseAddress, int> outputs) =>
    BtcTransaction(
      inputs: [TxInput(txId: inputTxId, txIndex: 0)],
      outputs: [
        for (final MapEntry(key: address, value: amount) in outputs.entries)
          TxOutput(amount: BigInt.from(amount), scriptPubKey: address.toScriptPubKey()),
      ],
    );

ElectrumTransactionInfo _sent(String id, {int? account}) => ElectrumTransactionInfo(
      WalletType.bitcoin,
      id: id,
      height: _height,
      amount: Money.fromInt(30000, CryptoCurrency.btc),
      fee: Money.fromInt(1000, CryptoCurrency.btc),
      direction: TransactionDirection.outgoing,
      isPending: false,
      date: DateTime(2026),
      confirmations: 1,
      accountIndex: account,
    );

void main() {
  late _FakeClient client;
  late ElectrumWallet wallet;
  late BitcoinAddressRecord receive;
  late BitcoinAddressRecord change;
  late List<BitcoinAddressRecord> savings;

  setUpAll(() async {
    FrozenCoinsStore.instance = _NoFrozenCoins();
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute(
      "CREATE TABLE walletInfoAddress "
          "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
          "address TEXT)",
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = _FakeClient();
    receive = _record(0);
    change = _record(0, isChange: true);
    savings = [for (var i = 0; i < 3; i++) _record(i, account: 1)];
    wallet = _wallet(client, [
      receive,
      change,
      ...savings,
      _record(_farIndex),
      _record(_farIndex, isChange: true),
      _record(_farIndex, account: 1),
    ]);
  });

  void listInHistory(BitcoinAddressRecord record, String txId) =>
      client.history[record.getScriptHash(_network)] = [txId];

  Future<void> scan() async {
    await wallet.fetchTransactionsForAddressType({}, SegwitAddresType.p2wpkh);
    await wallet.resolveQueuedTransactionDetails();
  }

  Future<String> send(int amount, {required String to}) async {
    final pending = await wallet.createTransaction(
      BitcoinTransactionCredentials(
        [
          OutputInfo(
            address: to,
            sendAll: false,
            isParsedAddress: false,
            cryptoAmount: Money.fromInt(amount, CryptoCurrency.btc),
          ),
        ],
        priority: BitcoinTransactionPriority.medium,
        feeRate: 2,
      ),
    );
    await pending.commit();
    await wallet.resolveQueuedTransactionDetails();
    await pumpEventQueue();
    return pending.id;
  }

  ElectrumTransactionInfo? entry(String key) => wallet.transactionHistory.transactions[key];

  group("resolving queued transactions", () {
    test("gives each account of a transfer its own entry", () async {
      final funding = _transaction("11" * 32, {_parse(receive): 100000});
      final tx = _transaction(
        funding.txId(),
        {_parse(savings.first): 30000, _parse(change): 69000},
      );
      client
        ..add(funding)
        ..add(tx);
      listInHistory(receive, tx.txId());
      listInHistory(savings.first, tx.txId());

      await scan();

      expect(entry("${tx.txId()}:0")!.direction, TransactionDirection.outgoing);
      expect(entry("${tx.txId()}:0")!.amount.amount.toInt(), 30000);
      expect(entry("${tx.txId()}:1")!.direction, TransactionDirection.incoming);
      expect(entry("${tx.txId()}:1")!.amount.amount.toInt(), 30000);
    });

    test("stops refetching when an account's entry never resolves", () async {
      final tx = _transaction("11" * 32, {_parse(receive): 30000});
      client.add(tx);
      wallet.transactionHistory.addOne(_sent(tx.txId(), account: 0));
      for (final record in savings) {
        listInHistory(record, tx.txId());
      }

      for (var i = 0; i < 5; i++) {
        await scan();
      }

      expect(client.fetches[tx.txId()], 3);
    });

    test("keeps the stored sent entry when adding a missing account", () async {
      final funding = _transaction("11" * 32, {_silentPaymentAddress: 100000});
      final tx = _transaction(
        funding.txId(),
        {_parse(savings.first): 30000, _parse(change): 69000},
      );
      client
        ..add(funding)
        ..add(tx);
      wallet.transactionHistory.addOne(_sent(tx.txId(), account: 0));
      listInHistory(savings.first, tx.txId());

      await scan();

      expect(entry("${tx.txId()}:0")!.direction, TransactionDirection.outgoing);
      expect(entry("${tx.txId()}:0")!.amount.amount.toInt(), 30000);
      expect(entry("${tx.txId()}:1")!.direction, TransactionDirection.incoming);
    });

    test("keeps a silent payment send stored without an account", () async {
      final funding = _transaction("11" * 32, {_silentPaymentAddress: 100000});
      final tx = _transaction(funding.txId(), {_externalAddress: 30000, _parse(change): 69000});
      client
        ..add(funding)
        ..add(tx);
      wallet.transactionHistory.addOne(_sent(tx.txId()));
      listInHistory(change, tx.txId());

      await scan();

      expect(wallet.transactionHistory.transactions.keys, ["${tx.txId()}:0"]);
      expect(entry("${tx.txId()}:0")!.direction, TransactionDirection.outgoing);
      expect(entry("${tx.txId()}:0")!.amount.amount.toInt(), 30000);
    });
  });

  group("after sending", () {
    void fundReceiveAddress() {
      final funding = _transaction("11" * 32, {_parse(receive): 100000});
      client.add(funding);
      client.unspents[receive.getScriptHash(_network)] = [
        {"tx_hash": funding.txId(), "tx_pos": 0, "value": 100000, "height": _height},
      ];
    }

    test("the receiving account gets its entry right away", () async {
      fundReceiveAddress();

      final id = await send(30000, to: savings.first.address);

      expect(entry("$id:0")!.direction, TransactionDirection.outgoing);
      expect(entry("$id:0")!.amount.amount.toInt(), 30000);
      expect(entry("$id:1")!.direction, TransactionDirection.incoming);
      expect(entry("$id:1")!.amount.amount.toInt(), 30000);
    });

    test("a self transfer is one entry showing the fee", () async {
      fundReceiveAddress();

      final id = await send(30000, to: receive.address);

      final sent = entry("$id:0")!;
      expect(wallet.transactionHistory.entriesFor(id), hasLength(1));
      expect(sent.additionalInfo["isSelfSend"], isTrue);
      expect(sent.amount, sent.fee);
    });

    test("spending silent payment funds stays sent", () async {
      final funding = _transaction("11" * 32, {_silentPaymentAddress: 100000});
      client.add(funding);
      wallet.transactionHistory.addOne(
        ElectrumTransactionInfo(
          WalletType.bitcoin,
          id: funding.txId(),
          height: _height,
          amount: Money.fromInt(100000, CryptoCurrency.btc),
          direction: TransactionDirection.incoming,
          isPending: false,
          date: DateTime(2026),
          confirmations: 1,
          isReceivedSilentPayment: true,
          unspents: [
            BitcoinSilentPaymentsUnspent(
              BitcoinSilentPaymentAddressRecord(
                _silentPaymentAddress.toAddress(_network),
                index: 0,
                isUsed: true,
                network: _network,
                silentPaymentTweak: _silentPaymentTweak,
                type: SegwitAddresType.p2tr,
                spendDerivationPath: SILENT_PAYMENTS_SPEND_PATH,
              ),
              funding.txId(),
              100000,
              0,
              silentPaymentTweak: _silentPaymentTweak,
              silentPaymentLabel: null,
            ),
          ],
        ),
      );

      final id = await send(30000, to: _externalAddress.toAddress(_network));

      expect(wallet.transactionHistory.entriesFor(id), hasLength(1));
      expect(entry("$id:0")!.direction, TransactionDirection.outgoing);
      expect(entry("$id:0")!.amount.amount.toInt(), 30000);
    });
  });
}
