import "dart:io";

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

const _originalPsbt = "cHNidP8BAA==";

void main() {
  final storage = PayjoinStorage();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final root = Directory.systemTemp.createTempSync("cw_payjoin_storage_");
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory("${root.path}/cake_wallet").createSync(recursive: true);
    await initDb();
  });

  tearDownAll(() => db?.close());

  Future<void> insertSender(String walletId, String pjUrl) => storage.insertSenderSession(
        pjUrl,
        walletId,
        BigInt.from(10000),
        originalPsbt: _originalPsbt,
      );

  Future<void> fallbackBroadcastFails(String pjUrl) async {
    await storage.markSenderSessionFallback(pjUrl);
    await storage.markSenderSessionCancelled(pjUrl);
    await storage.markSenderSessionFallbackFailed(pjUrl, "broadcast failed");
  }

  group("a failed sender fallback", () {
    test("leaves a cancelled payment cancelled and not resumable", () async {
      const walletId = "wallet-cancelled";
      const pjUrl = "https://payjo.in/CANCELLED";
      await insertSender(walletId, pjUrl);
      await storage.markSenderSessionCancelled(pjUrl);

      await fallbackBroadcastFails(pjUrl);

      final session = (await storage.getSenderSession(pjUrl))!;
      expect(session.status, PayjoinSessionStatus.cancelled.name);
      expect(session.usedFallback, isFalse);
      expect(session.error, "broadcast failed");
      expect(await storage.readAllOpenSessions(walletId), isEmpty);
    });

    test("keeps an in-progress payment open so it resumes", () async {
      const walletId = "wallet-in-progress";
      const pjUrl = "https://payjo.in/INPROGRESS";
      await insertSender(walletId, pjUrl);

      await fallbackBroadcastFails(pjUrl);

      final session = (await storage.getSenderSession(pjUrl))!;
      expect(session.status, PayjoinSessionStatus.inProgress.name);
      expect(session.usedFallback, isFalse);
      expect(
        (await storage.readAllOpenSessions(walletId)).map((session) => session.pjUri),
        [pjUrl],
      );
    });

    test("leaves a completed payjoin alone", () async {
      const walletId = "wallet-completed";
      const pjUrl = "https://payjo.in/COMPLETED";
      await insertSender(walletId, pjUrl);
      await storage.markSenderSessionFallback(pjUrl);
      await storage.markSenderSessionComplete(pjUrl, "txid");

      await storage.markSenderSessionFallbackFailed(pjUrl, "broadcast failed");

      final session = (await storage.getSenderSession(pjUrl))!;
      expect(session.status, PayjoinSessionStatus.success.name);
      expect(session.error, isNull);
    });
  });

  test("a waiting receiver session keeps its start time when it is resumed", () async {
    const endpoint = "https://payjo.in/RECEIVER";
    await storage.insertReceiverSession(endpoint, "wallet-receiver");

    final started = (await storage.markReceiverSessionWaiting(endpoint))!;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final resumed = await storage.markReceiverSessionWaiting(endpoint);

    final session = (await storage.getReceiverSession(endpoint))!;
    expect(resumed?.millisecondsSinceEpoch, started.millisecondsSinceEpoch);
    expect(session.inProgressSince?.millisecondsSinceEpoch, started.millisecondsSinceEpoch);
    expect(session.status, PayjoinSessionStatus.waiting.name);
  });

  test("a receiver session is dated from when the sender's original arrived", () async {
    const endpoint = "https://payjo.in/RECEIVER_PAID";
    await storage.insertReceiverSession(endpoint, "wallet-receiver");
    final started = (await storage.markReceiverSessionWaiting(endpoint))!;

    await Future<void>.delayed(const Duration(milliseconds: 10));
    await storage.markReceiverSessionInProgress(endpoint);
    final arrived = (await storage.getReceiverSession(endpoint))!.inProgressSince!;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await storage.markReceiverSessionInProgress(endpoint);

    final session = (await storage.getReceiverSession(endpoint))!;
    expect(arrived.isAfter(started), isTrue);
    expect(session.inProgressSince?.millisecondsSinceEpoch, arrived.millisecondsSinceEpoch);
    expect(session.status, PayjoinSessionStatus.inProgress.name);
  });
}
