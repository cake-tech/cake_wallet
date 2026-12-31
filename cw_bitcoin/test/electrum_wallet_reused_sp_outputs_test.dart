import "dart:async";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/bitcoin_wallet.dart";
import "package:cw_core/coin_control/frozen_coins_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";

import "helpers/fakes.dart";
import "helpers/fixtures.dart";

const _network = BitcoinNetwork.mainnet;

void main() {
  late FakeElectrumClient client;
  late BitcoinWallet wallet;

  final receive = testP2wpkhAddresses("m/84'/0'/0'/0", 1).single;
  final output = testSilentPaymentRecord();
  final outputScriptHash = output.getScriptHash(_network);
  final funding = testTransaction("11" * 32, {testSilentPaymentOutput: 100000});
  final repeat = testTransaction("22" * 32, {testSilentPaymentOutput: 5000});

  setUpAll(openFullTestDatabase);
  tearDownAll(() => db?.close());

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FrozenCoinsStore.instance = FakeFrozenCoinsStore();
    client = FakeElectrumClient()
      ..connected = true
      ..add(funding)
      ..add(repeat);
    final walletInfo = testWalletInfo("reused_sp_outputs_test");
    wallet = testBitcoinWallet(walletInfo: walletInfo, client: client);
    wallet
      ..transactionHistory = InMemoryHistory(walletInfo)
      ..walletAddresses = TestBitcoinAddresses(
        walletInfo,
        accounts: wallet.accounts,
        masterHd: testMaster,
        records: testRecords([receive]),
      );
    wallet.walletAddresses.addSilentAddresses([output]);
    wallet.transactionHistory.addOne(testScannedSilentPayment(funding.txId(), 100000));
  });

  Map<String, dynamic> serverCoin(String txId, int value) =>
      {"tx_hash": txId, "tx_pos": 0, "value": value, "height": client.height};

  void serverHolds(Map<String, int> coins) => client.unspents[outputScriptHash] = [
        for (final MapEntry(key: txId, value: value) in coins.entries) serverCoin(txId, value),
      ];

  Future<int> confirmed() async => (await wallet.fetchBalances()).confirmed.amount.toInt();

  List<int> coinValues() => wallet.unspentCoins.map((coin) => coin.value).toList()..sort();

  test("while off, the server is never asked about an output", () async {
    serverHolds({funding.txId(): 100000, repeat.txId(): 5000});

    await wallet.updateAllUnspents();

    expect(client.unspentRequests, isNot(contains(outputScriptHash)));
    expect(coinValues(), [100000]);
    expect(await confirmed(), 100000);
  });

  group("while on", () {
    setUp(() => wallet.recoverReusedSilentPaymentOutputs = true);

    test("finds a second payment to the same output and counts each coin once", () async {
      serverHolds({funding.txId(): 100000, repeat.txId(): 5000});

      await wallet.updateAllUnspents();

      expect(coinValues(), [5000, 100000]);
      expect(wallet.unspentCoins, everyElement(isA<BitcoinSilentPaymentsUnspent>()));
      expect(await confirmed(), 105000);
    });

    test("counts a frozen output coin as frozen", () async {
      serverHolds({funding.txId(): 100000});
      await wallet.updateAllUnspents();
      await FrozenCoinsStore.instance.setFrozen(
        wallet.walletInfo.internalId,
        wallet.unspentCoins.single.id,
        true,
      );

      final balance = await wallet.fetchBalances();

      expect(balance.frozen.amount.toInt(), 100000);
    });

    test("forgets a coin spent elsewhere, also after turning the setting off", () async {
      serverHolds({});

      await wallet.updateAllUnspents();
      wallet.recoverReusedSilentPaymentOutputs = false;
      await wallet.updateAllUnspents();

      expect(wallet.unspentCoins, isEmpty);
      expect(await confirmed(), 0);
    });

    test("an outdated answer does not drop coins", () async {
      serverHolds({});
      final gate = client.unspentGate = Completer<void>();
      final outdated = wallet.updateAllUnspents();
      serverHolds({funding.txId(): 100000});

      await wallet.updateAllUnspents();
      gate.complete();
      await outdated;

      expect(coinValues(), [100000]);
      expect(
        wallet.transactionHistory.transactions.values.single.unspents,
        hasLength(1),
      );
    });
  });

  group("turning the setting on", () {
    setUp(() {
      serverHolds({funding.txId(): 100000, repeat.txId(): 5000});
      client.history[outputScriptHash] = [funding.txId(), repeat.txId()];
    });

    test("lists the second payment without listing the first one twice", () async {
      await wallet.setRecoverReusedSilentPaymentOutputs(enabled: true);

      expect(wallet.transactionHistory.entriesFor(funding.txId()), hasLength(1));
      expect(wallet.transactionHistory.entriesFor(repeat.txId()), hasLength(1));
      expect(
        wallet.transactionHistory.entriesFor(repeat.txId()).single.amount.currency,
        CryptoCurrency.btc,
      );
      expect(coinValues(), [5000, 100000]);
    });

    test("watches the output until the setting is turned off again", () async {
      await wallet.setRecoverReusedSilentPaymentOutputs(enabled: true);
      final notifications = client.subscriptions[outputScriptHash]!;
      final third = testTransaction("33" * 32, {testSilentPaymentOutput: 700});
      client.add(third);

      serverHolds({funding.txId(): 100000, repeat.txId(): 5000, third.txId(): 700});
      notifications.add("changed");
      await waitFor(() => wallet.unspentCoins.length == 3);
      expect(coinValues(), [700, 5000, 100000]);

      await wallet.setRecoverReusedSilentPaymentOutputs(enabled: false);
      client.unspentRequests.clear();
      notifications.add("changed");
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(client.unspentRequests, isEmpty);
    });
  });

  test("an output record keeps its script hash when saved", () {
    final saved = BitcoinSilentPaymentAddressRecord.fromJSON(output.toJSON(), network: _network);

    expect(saved.getScriptHash(_network), outputScriptHash);
    expect(saved.silentPaymentTweak, testSilentPaymentTweak);
  });
}
