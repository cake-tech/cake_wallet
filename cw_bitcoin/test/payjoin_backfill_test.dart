import "dart:io";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_wallet.dart";
import "package:cw_bitcoin/payjoin/manager.dart";
import "package:cw_bitcoin/payjoin/storage.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/payjoin_session.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

class _Wallet implements BitcoinWalletBase {
  _Wallet(this.id);

  @override
  final String id;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final _receiver = ECPrivate.fromBytes(List<int>.generate(32, (i) => i + 1)).getPublic();
final _address = _receiver.toP2wpkhAddress().toAddress(BitcoinNetwork.mainnet);
final _originalTxId = "0123456789abcdef" * 4;
final _originalInput = "$_originalTxId:0";
final _contributedInput = "${"fedcba9876543210" * 4}:1";

String _original() {
  final tx = BtcTransaction(
    inputs: [TxInput(txId: _originalTxId, txIndex: 0)],
    outputs: [
      TxOutput(
        amount: BigInt.from(100000),
        scriptPubKey: _receiver.toP2wpkhAddress().toScriptPubKey(),
      ),
    ],
  );
  return "RAW:${tx.serialize()}";
}

void main() {
  final storage = PayjoinStorage();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final root = Directory.systemTemp.createTempSync("cw_payjoin_backfill_");
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory("${root.path}/cake_wallet").createSync(recursive: true);
    await initDb();
  });

  tearDownAll(() => db?.close());

  Future<PayjoinManager> managerWithStalledReceiver(String walletId, String endpoint) async {
    await storage.insertReceiverSession(endpoint, walletId, recipientAddress: _address);
    await storage.mutateReceiver(endpoint, (session) {
      session
        ..status = PayjoinSessionStatus.unrecoverable.name
        ..originalPsbt = _original()
        ..rawAmount = "100000";
    });
    await storage.reserveReceiverInputs(endpoint, {_contributedInput}, DateTime.now());
    return PayjoinManager(storage, _Wallet(walletId));
  }

  Future<PayjoinSession> storedOnceSettled(String endpoint) async {
    for (var i = 0; i < 50; i++) {
      final session = (await storage.getReceiverSession(endpoint))!;
      if (session.status == PayjoinSessionStatus.success.name) {
        return session;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return (await storage.getReceiverSession(endpoint))!;
  }

  group("matching a transaction to a receiver session by its address", () {
    test("ignores a payment that spends none of the session's inputs", () async {
      const endpoint = "https://payjo.in/UNRELATED";
      final manager = await managerWithStalledReceiver("wallet-unrelated", endpoint);

      final matched = await manager.sessionForTxIdWithBackfill(
        "cc" * 32,
        [_address],
        spentOutpoints: {"${"dd" * 32}:1"},
      );

      expect(matched, isNull);
      final session = (await storage.getReceiverSession(endpoint))!;
      expect(session.status, PayjoinSessionStatus.unrecoverable.name);
      expect(session.txId ?? "", isEmpty);
    });

    test("ignores a stored transaction whose inputs aren't known", () async {
      const endpoint = "https://payjo.in/STORED";
      final manager = await managerWithStalledReceiver("wallet-stored", endpoint);

      final matched = await manager.sessionForTxIdWithBackfill("cc" * 32, [_address]);

      expect(matched, isNull);
      expect((await storage.getReceiverSession(endpoint))!.txId ?? "", isEmpty);
    });

    test("ignores the payer's later payment that reuses an input of the original", () async {
      const endpoint = "https://payjo.in/RETRY";
      final manager = await managerWithStalledReceiver("wallet-retry", endpoint);

      final matched = await manager.sessionForTxIdWithBackfill(
        "cc" * 32,
        [_address],
        spentOutpoints: {_originalInput, "${"dd" * 32}:1"},
      );

      expect(matched, isNull);
      final session = (await storage.getReceiverSession(endpoint))!;
      expect(session.status, PayjoinSessionStatus.unrecoverable.name);
      expect(session.txId ?? "", isEmpty);
    });

    test("links the payjoin, which spends the original's inputs and the session's coin", () async {
      const endpoint = "https://payjo.in/PAYJOIN";
      final manager = await managerWithStalledReceiver("wallet-payjoin", endpoint);
      final payjoinTxId = "ee" * 32;

      final matched = await manager.sessionForTxIdWithBackfill(
        payjoinTxId,
        [_address],
        spentOutpoints: {_originalInput, _contributedInput},
      );

      expect(matched?.receiver, endpoint);
      final session = await storedOnceSettled(endpoint);
      expect(session.status, PayjoinSessionStatus.success.name);
      expect(session.txId, payjoinTxId);
    });
  });
}
