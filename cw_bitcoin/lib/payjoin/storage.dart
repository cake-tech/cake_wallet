import "dart:async";

import "package:cw_bitcoin/psbt/utils.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/payjoin_session.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

typedef ReceiverReservation = ({Set<String> outpoints, DateTime at});

/// SQLite-backed persistence for payjoin sessions (table `PayjoinSession`).
///
/// Replaces the former Hive `PayjoinSessions` box. Rows are keyed by the same
/// `pj_recv_<endpoint>` / `pj_send_<pjUri>` identifiers the box used, so UI
/// session ids are unchanged. [changes] is a process-wide broadcast stream
/// (multiple [PayjoinStorage] instances exist — one per wallet — so the
/// stream is static) that fires after every mutation, replacing the old
/// `box.watch()` reactivity.
class PayjoinStorage {
  static final StreamController<void> _changesController = StreamController<void>.broadcast();

  /// Fires after every session insert/update/delete.
  static Stream<void> get changes => _changesController.stream;

  static const String _tableName = "PayjoinSession";

  static const String _receiverPrefix = "pj_recv_";
  static const String _senderPrefix = "pj_send_";

  Database get _db => db!;

  PayjoinSession _fromRow(Map<String, Object?> row) => PayjoinSession(
        walletId: row["walletId"] as String,
        sender: row["sender"] as String?,
        receiver: row["receiver"] as String?,
        pjUri: row["pjUri"] as String?,
        status: row["status"] as String,
        inProgressSince: row["inProgressSince"] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(row["inProgressSince"] as int),
        rawAmount: row["rawAmount"] as String?,
      )
        ..txId = row["txId"] as String?
        ..error = row["error"] as String?
        ..originalPsbt = row["originalPsbt"] as String?
        ..usedFallback = (row["usedFallback"] as int? ?? 0) != 0
        ..recipientAddress = row["recipientAddress"] as String?;

  Map<String, Object?> _toRow(String sessionId, PayjoinSession session) => {
        "sessionId": sessionId,
        "walletId": session.walletId,
        "sender": session.sender,
        "receiver": session.receiver,
        "pjUri": session.pjUri,
        "status": session.status,
        "inProgressSince": session.inProgressSince?.millisecondsSinceEpoch,
        "txId": session.txId,
        "rawAmount": session.rawAmount,
        "error": session.error,
        "originalPsbt": session.originalPsbt,
        "usedFallback": session.usedFallback ? 1 : 0,
        "recipientAddress": session.recipientAddress,
        "originalTxId": _originalTxId(session.originalPsbt),
      };

  static String? _originalTxId(String? originalPsbt) {
    if (originalPsbt == null || originalPsbt.isEmpty) {
      return null;
    }
    try {
      return storedOriginalTransaction(originalPsbt).txId();
    } catch (_) {
      return null;
    }
  }

  Future<void> _upsert(String sessionId, PayjoinSession session) async {
    final row = _toRow(sessionId, session);
    // Update in place when the row exists so its rowid is preserved: the Hive
    // box kept insertion order across updates, and REPLACE would delete and
    // reinsert the row, moving an updated session to the end of the list.
    final updated =
        await _db.update(_tableName, row, where: "sessionId = ?", whereArgs: [sessionId]);
    if (updated == 0) {
      await _db.insert(_tableName, row, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    _changesController.add(null);
  }

  /// Loads the session for [sessionId], applies [change], and persists it.
  /// Mirrors the old read-mutate-`session.save()` pattern; safe under the
  /// single-threaded event loop.
  Future<void> _mutate(
    String sessionId,
    void Function(PayjoinSession) change,
  ) async {
    final session = await _getSessionByKey(sessionId);
    if (session == null) {
      return;
    }
    change(session);
    await _upsert(sessionId, session);
  }

  Future<void> insertReceiverSession(
    String receiverId,
    String walletId, {
    String? recipientAddress,
  }) =>
      _upsert(
        "$_receiverPrefix$receiverId",
        PayjoinSession(
          walletId: walletId,
          receiver: receiverId,
        )..recipientAddress = recipientAddress,
      );

  Future<PayjoinSession?> getUnusedActiveReceiverSession(String walletId) async {
    final rows = await _db.query(
      _tableName,
      where: "walletId = ? AND status = ? AND sender IS NULL",
      whereArgs: [walletId, PayjoinSessionStatus.created.name],
      // Oldest first — mirrors the insertion order the Hive box iterated in.
      orderBy: "rowid ASC",
      limit: 1,
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  Future<void> markReceiverSessionComplete(
    String sessionId,
    String txId,
    String amount, {
    bool usedFallback = false,
  }) async {
    final key = "$_receiverPrefix$sessionId";
    final session = (await _getSessionByKey(key))!;
    session
      ..status = PayjoinSessionStatus.success.name
      ..rawAmount = amount
      ..usedFallback = usedFallback;
    if (txId.isNotEmpty) {
      session.txId = txId;
    }
    await _upsert(key, session);
  }

  Future<void> markReceiverSessionUnrecoverable(String sessionId, String reason) =>
      _mutate("$_receiverPrefix$sessionId", (session) {
        session.status = PayjoinSessionStatus.unrecoverable.name;
        session.error = reason;
      });

  /// Marks the session cancelled by an explicit user action. Clears any
  /// stale error so the UI shows a clean "Cancelled" status.
  Future<void> markReceiverSessionCancelled(String sessionId) =>
      _mutate("$_receiverPrefix$sessionId", (session) {
        session.status = PayjoinSessionStatus.cancelled.name;
        session.error = null;
      });

  /// Marks the session in progress. Leaving [PayjoinSessionStatus.waiting]
  /// dates it to now, when the sender's original arrived.
  Future<void> markReceiverSessionInProgress(String sessionId) =>
      _mutate("$_receiverPrefix$sessionId", (session) {
        if (session.status == PayjoinSessionStatus.waiting.name) {
          session.inProgressSince = DateTime.now();
        }
        session.status = PayjoinSessionStatus.inProgress.name;
        session.inProgressSince ??= DateTime.now();
      });

  /// Marks the session waiting for the sender's original and returns when the
  /// session started.
  Future<DateTime?> markReceiverSessionWaiting(String sessionId) async {
    DateTime? since;
    await _mutate("$_receiverPrefix$sessionId", (session) {
      session.status = PayjoinSessionStatus.waiting.name;
      since = session.inProgressSince ??= DateTime.now();
    });
    return since;
  }

  Future<void> insertSenderSession(
    String pjUrl,
    String walletId,
    BigInt amount, {
    String? originalPsbt,
    int? networkFeesSatPerVb,
    String? recipientAddress,
  }) =>
      _upsert(
        "$_senderPrefix$pjUrl",
        PayjoinSession(
          walletId: walletId,
          pjUri: pjUrl,
          sender: "v2",
          status: PayjoinSessionStatus.inProgress.name,
          inProgressSince: DateTime.now(),
          rawAmount: amount.toString(),
        )
          ..originalPsbt = originalPsbt
          ..recipientAddress = recipientAddress,
      );

  Future<void> markSenderSessionFallback(String pjUrl) =>
      _mutate("$_senderPrefix$pjUrl", (session) {
        session.usedFallback = true;
      });

  /// Undoes [markSenderSessionFallback] when the fallback broadcast failed,
  /// so the session shows again with its fallback button and keeps its
  /// status. Leaves the session alone if the payjoin itself completed in the
  /// meantime.
  Future<void> markSenderSessionFallbackFailed(String pjUrl, String reason) =>
      _mutate("$_senderPrefix$pjUrl", (session) {
        if (session.status == PayjoinSessionStatus.success.name) {
          return;
        }
        session
          ..usedFallback = false
          ..error = reason;
      });

  Future<void> markSenderSessionWaiting(String pjUrl) => _mutate("$_senderPrefix$pjUrl", (session) {
        session.status = PayjoinSessionStatus.waiting.name;
        session.inProgressSince ??= DateTime.now();
      });

  Future<void> markSenderSessionInProgress(String pjUrl) =>
      _mutate("$_senderPrefix$pjUrl", (session) {
        session.status = PayjoinSessionStatus.inProgress.name;
        session.inProgressSince ??= DateTime.now();
      });

  Future<void> markSenderSessionComplete(
    String pjUrl,
    String txId, {
    bool usedFallback = false,
  }) async {
    final key = "$_senderPrefix$pjUrl";
    final session = (await _getSessionByKey(key))!;
    session
      ..status = PayjoinSessionStatus.success.name
      ..txId = txId
      ..usedFallback = usedFallback;
    await _upsert(key, session);
  }

  Future<void> markSenderSessionUnrecoverable(String pjUrl, String reason) async {
    final key = "$_senderPrefix$pjUrl";
    final session = await _getSessionByKey(key);

    // Don't downgrade a session that has already broadcast via fallback.
    // The sender catch handler races with fallbackBroadcast — the session
    // is already marked success+usedFallback=true.
    if (session == null || session.usedFallback) {
      return;
    }

    session
      ..status = PayjoinSessionStatus.unrecoverable.name
      ..error = reason;
    await _upsert(key, session);
  }

  /// Marks the session cancelled by an explicit user action. Skips sessions
  /// that already broadcast (or are broadcasting) via fallback.
  Future<void> markSenderSessionCancelled(String pjUrl) async {
    final key = "$_senderPrefix$pjUrl";
    final session = await _getSessionByKey(key);
    if (session == null) {
      return;
    }
    if (session.usedFallback) {
      return;
    }
    if (session.status == PayjoinSessionStatus.success.name) {
      return;
    }

    session
      ..status = PayjoinSessionStatus.cancelled.name
      ..error = null;
    await _upsert(key, session);
  }

  Future<PayjoinSession?> getSenderSession(String pjUrl) =>
      _getSessionByKey("$_senderPrefix$pjUrl");

  /// All sender sessions across every wallet, oldest first.
  Future<List<PayjoinSession>> getSenderSessions() async {
    final rows = await _db.query(_tableName, where: "sender IS NOT NULL", orderBy: "rowid ASC");
    return rows.map(_fromRow).toList();
  }

  Future<PayjoinSession?> getReceiverSession(String receiverId) =>
      _getSessionByKey("$_receiverPrefix$receiverId");

  /// Public single-key lookup (full `pj_recv_*` / `pj_send_*` id).
  Future<PayjoinSession?> getSessionByKey(String key) => _getSessionByKey(key);

  Future<PayjoinSession?> _getSessionByKey(String key) async {
    final rows = await _db.query(
      _tableName,
      where: "sessionId = ?",
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  Future<PayjoinSession?> getSessionByTxId(String txId, {String? walletId}) async {
    final rows = await _rowsForTxId(txId, walletId);
    // Parity with the old linear scan: first matching session wins.
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  Future<List<Map<String, Object?>>> _rowsForTxId(String txId, String? walletId) {
    final where = StringBuffer("txId = ? AND txId != ?");
    final args = <Object?>[txId, ""];
    if (walletId != null) {
      where.write(" AND walletId = ?");
      args.add(walletId);
    }
    return _db.query(
      _tableName,
      where: where.toString(),
      whereArgs: args,
      orderBy: "rowid ASC",
    );
  }

  /// All sessions with their storage keys (`pj_recv_*` / `pj_send_*`),
  /// replacing the old `box.toMap()`.
  Future<List<MapEntry<String, PayjoinSession>>> readAllWithKeys() async {
    // rowid order matches the old Hive box's insertion order.
    final rows = await _db.query(_tableName, orderBy: "rowid ASC");
    return rows.map((row) => MapEntry(row["sessionId"]! as String, _fromRow(row))).toList();
  }

  /// Finds a non-sender session in [walletId] whose [PayjoinSession.recipientAddress]
  /// appears in [addresses]. Used to retroactively associate a broadcast tx
  /// with a receiver session whose worker never reached the
  /// `markReceiverSessionComplete` path (e.g. wallet-switch killed the worker
  /// mid-flight, or replay landed in a terminal FFI state that threw before
  /// the psbt was returned).
  ///
  /// The same script address can back multiple receiver sessions (one per
  /// receive-page visit), so only sessions that can still be pending are
  /// eligible (never a cancelled one, never one already tied to a txId; a
  /// success one without a txId still needs its tx) and the most recent one
  /// wins — older stale sessions must never
  /// absorb the outcome of a newer request.
  ///
  /// Among the transaction's [spentOutpoints] (`txid:vout`), there must also be
  /// an input of the session's original and the coin the session added to its
  /// proposal. Only the payjoin spends both.
  Future<PayjoinSession?> findReceiverSessionByRecipientAddress(
    String walletId,
    Set<String> addresses,
    Set<String> spentOutpoints,
  ) async {
    if (addresses.isEmpty || spentOutpoints.isEmpty) {
      return null;
    }
    PayjoinSession? best;
    for (final (session, contributedInputs) in await _pendingReceiverSessions(walletId)) {
      final recipient = session.recipientAddress;
      if (recipient == null || recipient.isEmpty || !addresses.contains(recipient)) {
        continue;
      }
      if (!contributedInputs.any(spentOutpoints.contains) ||
          !_spendsOriginalInput(session.originalPsbt, spentOutpoints)) {
        continue;
      }
      final bestSince = best?.inProgressSince;
      final since = session.inProgressSince;
      if (best == null || (since != null && (bestSince == null || since.isAfter(bestSince)))) {
        best = session;
      }
    }
    return best;
  }

  static bool _spendsOriginalInput(String? originalPsbt, Set<String> spentOutpoints) {
    if (originalPsbt == null || originalPsbt.isEmpty) {
      return false;
    }
    try {
      return storedOriginalTransaction(originalPsbt)
          .inputs
          .any((input) => spentOutpoints.contains("${input.txId}:${input.txIndex}"));
    } catch (_) {
      return false;
    }
  }

  Future<List<(PayjoinSession, List<String>)>> _pendingReceiverSessions(String walletId) async {
    final rows = await _db.query(
      _tableName,
      where: "walletId = ? AND sender IS NULL "
          "AND (txId IS NULL OR txId = '') "
          "AND status NOT IN (?, ?)",
      whereArgs: [
        walletId,
        PayjoinSessionStatus.success.name,
        PayjoinSessionStatus.cancelled.name,
      ],
      orderBy: "rowid ASC",
    );
    return [
      for (final row in rows)
        (_fromRow(row), (row["contributedInputs"] as String?)?.split(",") ?? const <String>[]),
    ];
  }

  Future<bool> hasActiveReceiverSession(String walletId) async {
    final count = await _db.rawQuery(
      "SELECT COUNT(*) AS c FROM $_tableName "
      "WHERE walletId = ? AND sender IS NULL AND status = ?",
      [walletId, PayjoinSessionStatus.inProgress.name],
    );
    return (count.first["c"] as int? ?? 0) > 0;
  }

  /// Loads the receiver session for [sessionId], applies [change], persists.
  /// Public escape hatch for the multi-field read-modify-write sites that
  /// previously mutated a Hive object and called `session.save()`.
  /// Returns false when the session doesn't exist.
  Future<bool> mutateReceiver(
    String sessionId,
    void Function(PayjoinSession session) change,
  ) async {
    final key = "$_receiverPrefix$sessionId";
    final session = await _getSessionByKey(key);
    if (session == null) {
      return false;
    }
    change(session);
    await _upsert(key, session);
    return true;
  }

  Future<void> storeReceiverPsbt(String sessionId, String psbt) =>
      _mutate("$_receiverPrefix$sessionId", (session) {
        session.originalPsbt = psbt;
      });

  /// Returns [PayjoinSession] for both sender (keyed by pjUri) and receiver
  /// (keyed by endpoint), or null if no match.
  Future<PayjoinSession?> getSessionByEndpoint(String endpoint) async =>
      await _getSessionByKey("$_senderPrefix$endpoint") ??
      await _getSessionByKey("$_receiverPrefix$endpoint");

  /// Records the inputs [endpoint]'s receiver session put into its proposal.
  Future<void> reserveReceiverInputs(String endpoint, Set<String> outpoints, DateTime at) async {
    await _db.update(
      _tableName,
      {
        "contributedInputs": outpoints.join(","),
        "contributedAt": at.millisecondsSinceEpoch,
      },
      where: "sessionId = ?",
      whereArgs: ["$_receiverPrefix$endpoint"],
    );
  }

  /// Inputs that [walletId]'s receiver sessions contributed since [since] to a
  /// proposal that can still be broadcast, keyed by endpoint.
  Future<Map<String, ReceiverReservation>> readReceiverReservations(
    String walletId,
    DateTime since,
  ) async {
    final rows = await _db.query(
      _tableName,
      columns: ["receiver", "contributedInputs", "contributedAt"],
      where: "walletId = ? AND sender IS NULL AND usedFallback = 0 AND status IN (?, ?, ?) "
          "AND contributedInputs IS NOT NULL AND contributedInputs != '' AND contributedAt >= ?",
      whereArgs: [
        walletId,
        PayjoinSessionStatus.waiting.name,
        PayjoinSessionStatus.inProgress.name,
        PayjoinSessionStatus.success.name,
        since.millisecondsSinceEpoch,
      ],
    );
    return {
      for (final row in rows)
        row["receiver"]! as String: (
          outpoints: (row["contributedInputs"]! as String).split(",").toSet(),
          at: DateTime.fromMillisecondsSinceEpoch(row["contributedAt"]! as int),
        ),
    };
  }

  /// The receiver sessions among [endpoints] whose proposal can no longer be
  /// broadcast: cancelled, failed, or settled by the sender's original.
  Future<Set<String>> readReleasedReceivers(Iterable<String> endpoints) async {
    final keys = endpoints.map((endpoint) => "$_receiverPrefix$endpoint").toList();
    if (keys.isEmpty) {
      return {};
    }
    final rows = await _db.query(
      _tableName,
      columns: ["receiver"],
      where: "sessionId IN (${List.filled(keys.length, "?").join(", ")}) "
          "AND (status IN (?, ?) OR usedFallback = 1)",
      whereArgs: [
        ...keys,
        PayjoinSessionStatus.cancelled.name,
        PayjoinSessionStatus.unrecoverable.name,
      ],
    );
    return {for (final row in rows) row["receiver"]! as String};
  }

  /// Include unrecoverable sessions that have a stored fallback PSBT so the
  /// "keep around until fallback broadcast" pattern works — the user can
  /// still see and broadcast the fallback tx even after the session failed.
  Future<List<PayjoinSession>> readAllOpenSessions(String walletId) async {
    final rows = await _db.query(
      _tableName,
      // Explicit user cancel is terminal — never resume, even with a stored
      // fallback PSBT (the user chose to abandon the payjoin). Unrecoverable
      // sessions are kept only while their fallback PSBT is still unused.
      where: "walletId = ? AND status NOT IN (?, ?) "
          "AND (status != ? OR (originalPsbt IS NOT NULL AND originalPsbt != '' "
          "AND usedFallback = 0))",
      whereArgs: [
        walletId,
        PayjoinSessionStatus.success.name,
        PayjoinSessionStatus.cancelled.name,
        PayjoinSessionStatus.unrecoverable.name,
      ],
      orderBy: "rowid ASC",
    );
    return rows.map(_fromRow).toList();
  }

  /// Sessions in [walletId] whose stored original transaction is [txId] and
  /// that have no recorded fallback, i.e. whose original may still be
  /// broadcast.
  Future<List<PayjoinSession>> readFallbackCandidates(String walletId, String txId) async {
    final rows = await _db.query(
      _tableName,
      where: "walletId = ? AND originalTxId = ? AND usedFallback = 0",
      whereArgs: [walletId, txId],
      orderBy: "rowid ASC",
    );
    return rows.map(_fromRow).toList();
  }

  /// Records the original's txid for sessions stored before that column
  /// existed.
  Future<void> backfillOriginalTxIds(String walletId) async {
    final rows = await _db.query(
      _tableName,
      columns: ["sessionId", "originalPsbt"],
      where: "walletId = ? AND originalTxId IS NULL "
          "AND originalPsbt IS NOT NULL AND originalPsbt != ''",
      whereArgs: [walletId],
    );
    for (final row in rows) {
      final txId = _originalTxId(row["originalPsbt"] as String?);
      if (txId == null) {
        continue;
      }
      await _db.update(
        _tableName,
        {"originalTxId": txId},
        where: "sessionId = ?",
        whereArgs: [row["sessionId"]],
      );
    }
  }

  Future<List<PayjoinSession>> readAllSessions(String walletId) async {
    final rows = await _db.query(
      _tableName,
      where: "walletId = ?",
      whereArgs: [walletId],
      orderBy: "rowid ASC",
    );
    return rows.map(_fromRow).toList();
  }
}
