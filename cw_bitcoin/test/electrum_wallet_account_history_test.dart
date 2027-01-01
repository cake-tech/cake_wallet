
import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_transaction_credentials.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/frozen_coins_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/transaction_direction.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";

import "helpers/fakes.dart";
import "helpers/fixtures.dart";

const _network = BitcoinNetwork.mainnet;
const _height = 800000;

/// An unused address far past the gap limit, so a scan does not discover more addresses.
const _farIndex = 100;

BitcoinAddressRecord _record(int index, {int account = 0, bool isChange = false}) =>
    BitcoinAddressRecord(
      generateP2WPKHAddress(
        hd: testMaster.derivePath("m/84'/0'/$account'/${isChange ? 1 : 0}") as Bip32Slip10Secp256k1,
        network: _network,
        index: index,
      ),
      index: index,
      accountIndex: account,
      isHidden: isChange,
      type: SegwitAddresType.p2wpkh,
      network: _network,
    );

final _externalAddress =
    ECPrivate.fromBytes(List<int>.filled(32, 7)).getPublic().toP2wpkhAddress();

ElectrumWallet _wallet(FakeElectrumClient client, List<BitcoinAddressRecord> records) {
  final walletInfo = testWalletInfo("account_history_test");
  final wallet = testElectrumWallet(
    walletInfo: walletInfo,
    client: client,
    accountLabels: {1: "Savings"},
  );
  return wallet
    ..transactionHistory = InMemoryHistory(walletInfo)
    ..walletAddresses =
        TestBitcoinAddresses(walletInfo, accounts: wallet.accounts, masterHd: testMaster, records: records);
}

BitcoinBaseAddress _parse(BitcoinAddressRecord record) =>
    RegexUtils.addressTypeFromStr(record.address, _network);

ElectrumTransactionInfo _sent(String id, {int? account}) => testTxInfo(
      id,
      amount: 30000,
      fee: 1000,
      account: account,
      direction: TransactionDirection.outgoing,
    );

void main() {
  late FakeElectrumClient client;
  late ElectrumWallet wallet;
  late BitcoinAddressRecord receive;
  late BitcoinAddressRecord change;
  late List<BitcoinAddressRecord> savings;

  setUpAll(() async {
    FrozenCoinsStore.instance = FakeFrozenCoinsStore();
    await openTestDatabase();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = FakeElectrumClient();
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
      final funding = testTransaction("11" * 32, {_parse(receive): 100000});
      final tx = testTransaction(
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
      final tx = testTransaction("11" * 32, {_parse(receive): 30000});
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
      final funding = testTransaction("11" * 32, {testSilentPaymentOutput: 100000});
      final tx = testTransaction(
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
      final funding = testTransaction("11" * 32, {testSilentPaymentOutput: 100000});
      final tx = testTransaction(funding.txId(), {_externalAddress: 30000, _parse(change): 69000});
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
      final funding = testTransaction("11" * 32, {_parse(receive): 100000});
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
      final funding = testTransaction("11" * 32, {testSilentPaymentOutput: 100000});
      client.add(funding);
      wallet.transactionHistory.addOne(testScannedSilentPayment(funding.txId(), 100000));

      final id = await send(30000, to: _externalAddress.toAddress(_network));

      expect(wallet.transactionHistory.entriesFor(id), hasLength(1));
      expect(entry("$id:0")!.direction, TransactionDirection.outgoing);
      expect(entry("$id:0")!.amount.amount.toInt(), 30000);
    });
  });
}
