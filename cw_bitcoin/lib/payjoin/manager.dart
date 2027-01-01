import "dart:async";
import "dart:convert";
import "dart:io";
import "dart:math";
import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_bitcoin/bitcoin_wallet.dart";
import "package:cw_bitcoin/payjoin/mailroom_manager.dart";
import "package:cw_bitcoin/payjoin/payjoin_event_store.dart";
import "package:cw_bitcoin/payjoin/payjoin_persister.dart";
import "package:cw_bitcoin/payjoin/payjoin_receive_worker.dart";
import "package:cw_bitcoin/payjoin/payjoin_send_worker.dart";
import "package:cw_bitcoin/payjoin/payjoin_session_errors.dart";
import "package:cw_bitcoin/payjoin/storage.dart";
import "package:cw_bitcoin/pending_bitcoin_transaction.dart";
import "package:cw_bitcoin/raw_transaction.dart";
import "package:cw_bitcoin/psbt/signer.dart" show UtxoWithPrivateKey;
import "package:cw_bitcoin/psbt/utils.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/cake_hive.dart";
import "package:cw_core/pathForWallet.dart";
import "package:cw_core/payjoin_default_servers.dart";
import "package:cw_core/payjoin_session.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:payjoin/payjoin.dart" as pj;

class PayjoinManager {
  PayjoinManager(this._payjoinStorage, this._wallet, {MailroomManager? mailroomManager})
      : _mailroomManager = mailroomManager ??
            MailroomManager(
              relayUrls: payjoinDefaultRelays,
              directoryUrls: payjoinDefaultDirectories,
            );

  final PayjoinStorage _payjoinStorage;
  final BitcoinWalletBase _wallet;
  final MailroomManager _mailroomManager;

  void configureMailroom({
    required List<String> relays,
    required List<String> directories,
  }) {
    _mailroomManager.setConfig(relays: relays, directories: directories);
  }

  /// True when the wallet has at least one spendable, non-frozen UTXO.
  /// Required to contribute a receiver input to a payjoin proposal.
  Future<bool> get canCreateReceiver => _wallet.isPayjoinAvailable;
  final PayjoinEventStore _eventStore = PayjoinEventStore();
  final Map<String, PayjoinReceiverWorker> _runningReceivers = {};
  final Map<String, PayjoinSenderWorker> _runningSenders = {};

  /// Receive address and start time of each receiver session that is still
  /// waiting for a proposal, keyed by endpoint.
  final Map<String, ({String address, DateTime since})> _waitingReceivers = {};
  final Set<String> _creatingReceiverAddresses = {};
  final Set<String> _resumingReceivers = {};
  final Set<String> _resumingSenders = {};

  /// Half of a receiver session's 24-hour lifetime, so a request Receive
  /// shows again still has about 12 hours or more left.
  static const _receiverReuseWindow = Duration(hours: 12);

  /// Inputs each receiver session put into its proposal, keyed by endpoint.
  /// Other sessions don't offer them until the session ends without its
  /// proposal or [_reservationLifetime] passes.
  final Map<String, ReceiverReservation> _receiverReservations = {};
  static const _reservationLifetime = Duration(hours: 24);

  Future<void>? _originalTxIdBackfill;

  /// Receiver sessions already closed for their confirmed transaction this run.
  final Set<String> _closedReceivers = {};

  var _logStreamController = StreamController<String>.broadcast();

  Stream<String> get logStream => _logStreamController.stream;
  StreamSubscription<String>? _logSubscription;

  Future<void> initPayjoin() async {
    await Future.wait([initLogging(), _eventStore.ensureOpen()]);
    await _deleteLegacyHiveBoxes();
  }

  /// One-time cleanup: payjoin sessions and their event logs lived in Hive
  /// boxes (`PayjoinSessions`, `PayjoinSessionEvents`) before the SQLite
  /// migration. The old dep kept protocol state in memory only, so nothing
  /// in those boxes is salvageable across an app restart — delete them from
  /// disk instead of migrating. Best-effort: missing boxes or a Hive failure
  /// must never block payjoin startup.
  Future<void> _deleteLegacyHiveBoxes() async {
    for (final boxName in ["PayjoinSessions", "PayjoinSessionEvents"]) {
      try {
        await CakeHive.deleteBoxFromDisk(boxName);
        writePayjoinLog("Deleted legacy Hive box $boxName");
      } catch (_) {
        // Box absent or Hive not initialized — nothing to clean up.
      }
    }
  }

  Future<void> initLogging() async {
    await _logSubscription?.cancel();
    _logStreamController = StreamController<String>.broadcast();

    try {
      final path = await pathForWalletDir(name: _wallet.name, type: _wallet.type);
      File("$path/payjoin.log")
          .create()
          .then(_subscribeToLogStream)
          .onError((e, s) => printV("$e\n$s"));
    } catch (e) {
      printV(e);
    }
  }

  void _subscribeToLogStream(File logFile) {
    _logSubscription = logStream.listen((logEntry) {
      logFile.writeAsString("$logEntry\n", mode: FileMode.writeOnlyAppend);
    });
  }

  void writePayjoinLog(String message) {
    if (_logStreamController.isClosed) {
      return;
    }
    try {
      _logStreamController.add(message);
    } catch (_) {}
  }

  Future<void> resumeSessions() async {
    _receiverReservations.addAll(
      await _payjoinStorage.readReceiverReservations(
        _wallet.id,
        DateTime.now().subtract(_reservationLifetime),
      ),
    );
    final allSessions = await _payjoinStorage.readAllOpenSessions(_wallet.id);

    for (final session in allSessions) {
      if (session.isSenderSession) {
        await _resumeSenderSession(session.pjUri ?? "");
      } else {
        await _resumeReceiverSession(session.receiver ?? "");
      }
    }
  }

  Future<void> _resumeReceiverSession(String sessionId) async {
    if (sessionId.isEmpty) {
      return;
    }

    try {
      await _eventStore.ensureOpen();
      final events = _eventStore.loadReceiver(sessionId);
      if (events.isEmpty) {
        await _payjoinStorage.markReceiverSessionUnrecoverable(
          sessionId,
          "Stale session from previous version",
        );
        return;
      }

      final persister = PayjoinReceiverPersister(_eventStore, sessionId);
      final replayResult = pj.replayReceiverEventLog(persister: persister);
      final state = replayResult.state();
      final address = _sessionAddress(sessionId, replayResult);
      final fallbackTx = state is pj.HasReplyableExceptionReceiveSession
          ? _sessionFallbackTx(sessionId, replayResult)
          : null;
      replayResult.dispose();

      if (state is pj.ClosedReceiveSession) {
        final stored = await _payjoinStorage.getReceiverSession(sessionId);
        final alreadySuccess = stored?.status == PayjoinSessionStatus.success.name;
        if (!alreadySuccess) {
          await _payjoinStorage.markReceiverSessionUnrecoverable(
            sessionId,
            "Session closed without producing a transaction",
          );
        }
        return;
      }

      // The worker tells the sender its proposal was rejected.
      if (state is pj.HasReplyableExceptionReceiveSession) {
        if (fallbackTx != null && fallbackTx.isNotEmpty) {
          await _payjoinStorage.storeReceiverPsbt(
            sessionId,
            "RAW:${BytesUtils.toHexString(fallbackTx)}",
          );
        }
        await _maybeResumeReceiverWorker(sessionId, address);
        return;
      }

      if (state is pj.ReceiverPendingFallbackReceiveSession) {
        try {
          await _storeReceiverFallback(sessionId, state, persister);
        } catch (e) {
          writePayjoinLog("[WARNING] Receiver($sessionId) fallback extraction: $e");
        }
        await _payjoinStorage.markReceiverSessionUnrecoverable(
          sessionId,
          "Fallback transaction ready to broadcast",
        );
        return;
      }

      if (state is pj.MonitorReceiveSession) {
        await _tryProcessOriginalPayloadFromEvents(sessionId);
        final stored = await _payjoinStorage.getReceiverSession(sessionId);
        final txId = stored?.txId ?? "";
        await _payjoinStorage.markReceiverSessionComplete(
          sessionId,
          txId,
          _receiverNetAmountFromEvents(sessionId) ?? stored?.rawAmount ?? "0",
          usedFallback: stored?.usedFallback ?? false,
        );
        writePayjoinLog("Receiver($sessionId) resume: proposal already posted, txId=$txId");
        if (txId.isNotEmpty) {
          await _tryCloseReceiver(sessionId, txId);
        }
        return;
      }

      // Non-terminal states — update status and spawn worker to continue
      // polling from the replayed event log.
      DateTime? waitingSince;
      if (state is pj.InitializedReceiveSession) {
        waitingSince = await _payjoinStorage.markReceiverSessionWaiting(sessionId);
      } else {
        await _payjoinStorage.markReceiverSessionInProgress(sessionId);
        writePayjoinLog("Receiver($sessionId) resume: ${state.runtimeType}");
      }
      // Backfill amount / fallback PSBT from the event log in case the
      // worker respawn replays past the payload-retrieval callback.
      await _tryProcessOriginalPayloadFromEvents(sessionId);
      await _maybeResumeReceiverWorker(sessionId, address);
      if (address != null && waitingSince != null && _runningReceivers.containsKey(sessionId)) {
        _waitingReceivers[sessionId] = (address: address, since: waitingSince);
      }
    } on pj.ReceiverReplayException catch (e) {
      if (e.isExpired()) {
        await _payjoinStorage.markReceiverSessionUnrecoverable(
          sessionId,
          "Session expired before completing",
        );
      } else {
        writePayjoinLog("[ERROR] Resume receiver($sessionId) $e");
      }
    } catch (e) {
      writePayjoinLog("[ERROR] Resume receiver($sessionId) $e");
    }
  }

  String? _sessionAddress(String sessionId, pj.ReplayResult replayResult) {
    try {
      final history = replayResult.sessionHistory();
      final pjUri = history.pjUri();
      final address = pjUri.address();
      pjUri.dispose();
      history.dispose();
      return address;
    } catch (e) {
      writePayjoinLog("[WARNING] Receiver($sessionId) session address: $e");
      return null;
    }
  }

  Uint8List? _sessionFallbackTx(String sessionId, pj.ReplayResult replayResult) {
    try {
      final history = replayResult.sessionHistory();
      final fallbackTx = history.fallbackTx();
      history.dispose();
      return fallbackTx;
    } catch (e) {
      writePayjoinLog("[WARNING] Receiver($sessionId) session fallback: $e");
      return null;
    }
  }

  pj.ResolvedBy? _classifyReceiver(String sessionId, Uint8List tx, {required bool close}) {
    final persister = PayjoinReceiverPersister(_eventStore, sessionId);
    final replay = pj.replayReceiverEventLog(persister: persister);
    final state = replay.state();
    replay.dispose();
    final resolution = pj.classifyReceiverTx(session: state, tx: tx);
    if (resolution == null) {
      return null;
    }
    try {
      final resolvedBy = resolution.resolvedBy();
      if (close) {
        pj.closeReceiverSession(session: state, resolution: resolution)
          ..save(persister: persister)
          ..dispose();
        writePayjoinLog("Receiver($sessionId) closed: resolved by ${resolvedBy.name}");
      }
      return resolvedBy;
    } finally {
      resolution.dispose();
    }
  }

  /// Closes receiver [sessionId] in the event log once its recorded
  /// transaction [txId] is confirmed. [txHex] and [confirmations] skip the
  /// fetch when the caller already has the raw transaction.
  Future<void> _tryCloseReceiver(
    String sessionId,
    String txId, {
    String? txHex,
    int? confirmations,
  }) async {
    if (_closedReceivers.contains(sessionId)) {
      return;
    }
    try {
      if (txHex == null || confirmations == null) {
        final bundle = await _wallet.getTransactionExpanded(hash: txId);
        txHex = bundle.hex;
        confirmations = bundle.confirmations;
      }
      if (confirmations <= 0 || txHex == null || txHex.isEmpty) {
        return;
      }
      await _eventStore.ensureOpen();
      final resolvedBy = _classifyReceiver(
        sessionId,
        Uint8List.fromList(BytesUtils.fromHexString(txHex)),
        close: true,
      );
      if (resolvedBy != null) {
        _closedReceivers.add(sessionId);
      }
    } catch (e) {
      writePayjoinLog("[WARNING] Receiver($sessionId) close: $e");
    }
  }

  /// Matches the wallet transaction [txId] against receiver sessions that
  /// the sender's original reached but that aren't tied to a broadcast
  /// transaction yet, and records the outcome on the session it resolves.
  Future<PayjoinSession?> _classifyAgainstReceivers(
    String txId,
    String txHex,
    int confirmations,
  ) async {
    final candidates = await _payjoinStorage.readUnresolvedReceiverSessions(_wallet.id);
    if (candidates.isEmpty) {
      return null;
    }
    await _eventStore.ensureOpen();
    final tx = Uint8List.fromList(BytesUtils.fromHexString(txHex));
    for (final session in candidates) {
      final sessionId = session.receiver;
      if (sessionId == null) {
        continue;
      }
      try {
        final resolvedBy = _classifyReceiver(sessionId, tx, close: confirmations > 0);
        if (resolvedBy == null || resolvedBy == pj.ResolvedBy.unrecognized) {
          continue;
        }
        writePayjoinLog("Receiver($sessionId) tx $txId resolved by ${resolvedBy.name}");
        _runningReceivers.remove(sessionId)
          ?..cancel()
          ..dispose();
        _waitingReceivers.remove(sessionId);
        switch (resolvedBy) {
          case pj.ResolvedBy.payjoin:
            await _payjoinStorage.markReceiverSessionComplete(
              sessionId,
              txId,
              _receiverNetAmountFromEvents(sessionId) ?? session.rawAmount ?? "0",
            );
            break;
          case pj.ResolvedBy.fallback:
            var total = 0;
            for (final output in BtcTransaction.fromRaw(txHex).outputs) {
              if (_wallet.isMine(output.scriptPubKey)) {
                total += output.amount.toInt();
              }
            }
            await _payjoinStorage.markReceiverSessionComplete(
              sessionId,
              txId,
              total.toString(),
              usedFallback: true,
            );
            break;
          case pj.ResolvedBy.unrecognized:
            continue;
        }
        return _payjoinStorage.getSessionByEndpoint(sessionId);
      } catch (e) {
        writePayjoinLog("[WARNING] Receiver($sessionId) classify $txId: $e");
      }
    }
    return null;
  }

  Future<void> _resumeSenderSession(String pjUri) async {
    try {
      await _eventStore.ensureOpen();
      final events = _eventStore.loadSender(pjUri);
      if (events.isEmpty) {
        // Mirror the receiver path: without an event log the protocol state
        // is gone (e.g. pre-upgrade session), so the session can never
        // progress — mark it unrecoverable instead of leaving it pending.
        // Sessions with a stored original PSBT keep their fallback-broadcast
        // affordance (readAllOpenSessions keeps them open).
        await _payjoinStorage.markSenderSessionUnrecoverable(
          pjUri,
          "Stale session from previous version",
        );
        return;
      }

      final persister = PayjoinSenderPersister(_eventStore, pjUri);
      final replayResult = pj.replaySenderEventLog(persister: persister);
      final state = replayResult.state();
      replayResult.dispose();

      if (state is pj.ClosedSendSession) {
        final outcome = state.inner;
        if (outcome.isAborted()) {
          await _payjoinStorage.markSenderSessionUnrecoverable(
            pjUri,
            "Session aborted without producing a transaction",
          );
          return;
        }

        // Closed(Success): protocol completed. If already marked success
        // in storage, nothing to do. Otherwise the prior run got the
        // proposal PSBT but couldn't broadcast (wallet was closed) — try
        // broadcast now with the fresh electrum client.
        final stored = await _payjoinStorage.getSenderSession(pjUri);
        if (stored?.status == PayjoinSessionStatus.success.name) {
          return;
        }
        final psbt = outcome.successPsbtBase64();
        if (psbt == null) {
          writePayjoinLog("Sender($pjUri) Closed(Success) but no PSBT available");
          await _payjoinStorage.markSenderSessionUnrecoverable(
            pjUri,
            "Could not retrieve finalized PSBT from completed session",
          );
          return;
        }
        try {
          // The FFI's Closed(Success) PSBT strips the sender's witness data
          // (final_script_witness = null) while keeping the receiver's. Re-sign
          // to populate the sender's signature before broadcasting.
          final utxos = await _wallet.getUtxoWithPrivateKeys();
          final finalizedPsbt = await _wallet.signPsbt(psbt, utxos);
          // Txid from the finalized bytes (commitPsbt's return), not the
          // unsigned tx: nested-segwit/legacy scriptSigs change it. The
          // catch derives the same txid, since a failed re-broadcast
          // returns nothing but still needs it for the on-chain check.
          late final String txId;
          try {
            txId = await _wallet.commitPsbt(finalizedPsbt);
            writePayjoinLog("Sender($pjUri) retry broadcast succeeded: $txId");
          } catch (e) {
            txId = getFinalizedTxIdFromPsbtV0(finalizedPsbt);
            // Re-broadcast of an already-known tx errors — the common case
            // here (prior run broadcast before the wallet closed). Confirm
            // the tx is actually on chain before claiming success; otherwise
            // fall through to the outer catch so the session stays
            // inProgress and retries on the next resume.
            writePayjoinLog("[WARNING] Sender($pjUri) retry broadcast failed: $e");
            final txHex = await _wallet.electrumClient.getTransactionHex(hash: txId);
            if (txHex.isEmpty) {
              // getTransactionHex returns '' (never throws) when the tx is
              // unknown to the server — the broadcast genuinely failed, so
              // fall through to the outer catch to keep the session
              // inProgress and retry on the next resume.
              throw PayjoinSessionError("tx $txId not found on chain");
            }
            writePayjoinLog("Sender($pjUri) tx $txId already on chain — marking complete");
          }
          await _payjoinStorage.markSenderSessionComplete(pjUri, txId);
        } catch (e) {
          writePayjoinLog("[WARNING] Sender($pjUri) retry broadcast failed: $e");
          // Keep inProgress — will retry on next resume
        }
        return;
      }

      if (state is pj.SenderPendingFallbackSendSession) {
        await _payjoinStorage.markSenderSessionUnrecoverable(
          pjUri,
          "Fallback transaction ready to broadcast",
        );
        return;
      }

      // Non-terminal states — update status and spawn worker to continue
      // polling from the replayed event log.
      if (state is pj.WithReplyKeySendSession) {
        await _payjoinStorage.markSenderSessionWaiting(pjUri);
      } else if (state is pj.PollingForProposalSendSession) {
        await _payjoinStorage.markSenderSessionInProgress(pjUri);
      } else {
        writePayjoinLog("Sender($pjUri) resume: ${state.runtimeType}");
      }
      await _maybeResumeSenderWorker(pjUri);
    } on pj.SenderReplayException catch (e) {
      if (e.isExpired()) {
        await _payjoinStorage.markSenderSessionUnrecoverable(
          pjUri,
          "Session expired before completing",
        );
      } else {
        writePayjoinLog("[ERROR] Resume sender($pjUri) $e");
      }
    } catch (e) {
      writePayjoinLog("[ERROR] Resume sender($pjUri) $e");
    }
  }

  Future<pj.OhttpKeys> _fetchOhttpKeys(String directory) =>
      _mailroomManager.fetchOhttpKeysFromDirectory(directory);

  /// Creates and persists the sender session for [pjUrl], then posts and
  /// polls it in the background.
  ///
  /// The session is built before this returns, so the caller (the pending
  /// transaction's commit) fails instead of reporting the payment as sent
  /// when the payjoin can't start: endpoint already used, payee output not
  /// matching the request's `amount=`, unsupported URI, ...
  Future<void> initSender({
    required String pjUrl,
    required String originalPsbt,
    required BigInt amount,
    required int networkFeesSatPerVb,
    String? recipientAddress,
  }) async {
    final pjUri = _pjParam(pjUrl);
    if (pjUri == null) {
      throw const PayjoinSessionError("Error initializing Payjoin Sender: missing pj parameter");
    }
    await _eventStore.ensureOpen();
    if (await senderEndpointUse(pjUrl) != null) {
      writePayjoinLog("Sender($pjUri) refused: endpoint already used");
      throw const PayjoinEndpointAlreadyUsedError();
    }

    try {
      PayjoinSenderWorker.createSession(
        psbtBase64: originalPsbt,
        pjUriString: pjUrl,
        minFeeRateSatPerKwu: networkFeesSatPerVb * 250,
        persister: PayjoinSenderPersister(_eventStore, pjUri),
      );
    } on PayjoinEndpointAlreadyUsedError {
      rethrow;
    } catch (e) {
      writePayjoinLog("[ERROR] Sender($pjUri) build failed: $e");
      throw PayjoinSessionError("Error initializing Payjoin Sender: $e");
    }
    writePayjoinLog("Sender($pjUri) Created");

    await _payjoinStorage.insertSenderSession(
      pjUri,
      _wallet.id,
      amount,
      originalPsbt: originalPsbt,
      networkFeesSatPerVb: networkFeesSatPerVb,
      recipientAddress: recipientAddress,
    );

    // Never leave an earlier worker appending to the same event log.
    _runningSenders.remove(pjUri)
      ?..cancel()
      ..dispose();
    await _maybeResumeSenderWorker(pjUri);
  }

  /// Returns how an earlier send in ANY wallet already used the `pj=`
  /// endpoint of [pjUriString], or null when no send ever reached the
  /// payjoin protocol with it.
  ///
  /// Sender sessions and their event logs are keyed by the endpoint, and an
  /// endpoint is a single-use mailbox: a second send to it would replay the
  /// earlier session (paying the earlier amount) or collide with it.
  Future<PayjoinEndpointUse?> senderEndpointUse(String? pjUriString) async {
    final endpoint = _pjParam(pjUriString);
    if (endpoint == null) {
      return null;
    }
    final key = normalizePjEndpoint(endpoint);

    await _eventStore.ensureOpen();
    final uses = <PayjoinEndpointUse>{};
    for (final session in await _payjoinStorage.getSenderSessions()) {
      final sessionEndpoint = session.pjUri;
      if (sessionEndpoint == null || normalizePjEndpoint(sessionEndpoint) != key) {
        continue;
      }
      final use = _senderEndpointUse(session);
      if (use != null) {
        uses.add(use);
      }
    }
    // An open session needs the user's attention most; a cancelled one may
    // still be broadcast by the receiver.
    for (final use in const [
      PayjoinEndpointUse.pending,
      PayjoinEndpointUse.cancelled,
      PayjoinEndpointUse.paid,
    ]) {
      if (uses.contains(use)) {
        return use;
      }
    }
    return null;
  }

  PayjoinEndpointUse? _senderEndpointUse(PayjoinSession session) {
    if (session.usedFallback || session.status == PayjoinSessionStatus.success.name) {
      return PayjoinEndpointUse.paid;
    }
    // No protocol events: the sender was never built, so nothing reached
    // the receiver and the request can be paid again.
    if (_eventStore.loadSender(session.pjUri!).isEmpty) {
      return null;
    }
    if (session.status == PayjoinSessionStatus.cancelled.name) {
      return PayjoinEndpointUse.cancelled;
    }
    return PayjoinEndpointUse.pending;
  }

  /// Bounds for [receiverMaxFeeRateSatPerVb]. The floor keeps payjoins
  /// working when the fee estimate is unavailable (the wallet then reports
  /// 1 sat/vB); the ceiling bounds the worst case for one P2WPKH input
  /// (272 WU) to ~68k sats.
  static const int minReceiverMaxFeeRateSatPerVb = 10;
  static const int maxReceiverMaxFeeRateSatPerVb = 1000;

  /// The highest effective fee rate the receiver will pay for its own input:
  /// twice the current fast estimate, clamped to
  /// [minReceiverMaxFeeRateSatPerVb]..[maxReceiverMaxFeeRateSatPerVb].
  /// A sender asking for more (`minfeerate`) gets no payjoin and falls back
  /// to its original transaction.
  static int receiverMaxFeeRateSatPerVb(int fastFeeRateSatPerVb) =>
      (fastFeeRateSatPerVb * 2).clamp(minReceiverMaxFeeRateSatPerVb, maxReceiverMaxFeeRateSatPerVb);

  int _receiverMaxFeeRateSatPerVb() =>
      receiverMaxFeeRateSatPerVb(_wallet.feeRate(BitcoinTransactionPriority.fast));

  /// The raw `pj=` value of a BIP21 URI, as used for the sender session keys.
  static String? _pjParam(String? bip21) {
    if (bip21 == null || bip21.isEmpty) {
      return null;
    }
    final Map<String, String> params;
    try {
      params = Uri.parse(bip21).queryParameters;
    } catch (_) {
      return null;
    }
    final pj = params["pj"] ?? params["PJ"];
    return pj == null || pj.isEmpty ? null : pj;
  }

  /// Compares endpoints by directory and mailbox only. QR codes often
  /// uppercase the whole URI (the mailbox id is case-insensitive bech32),
  /// and the fragment carries per-request receiver parameters.
  static String normalizePjEndpoint(String endpoint) {
    final trimmed = endpoint.trim();
    var normalized =
        (Uri.tryParse(trimmed)?.removeFragment().toString() ?? trimmed.split("#").first)
            .toLowerCase();
    while (normalized.endsWith("/")) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  /// Returns true when [pjUriString]'s `pj=` endpoint resolves to a
  /// receiver session owned by THIS wallet. Used by the send flow to
  /// silently downgrade a self-addressed payjoin URI to a regular self-send
  /// (the receiver would reject such a proposal at BIP78's
  /// `checkInputsNotOwned` anyway). Returns false for malformed URIs or
  /// endpoints that don't match any local receiver session.
  Future<bool> isSelfSendPayjoinUri(String? pjUriString) async {
    if (pjUriString == null || pjUriString.isEmpty) {
      return false;
    }
    String endpoint;
    try {
      final pjUri = pj.Uri.parse(uri: pjUriString).checkPjSupported();
      endpoint = pjUri.pjEndpoint();
    } catch (_) {
      return false;
    }
    final ownReceiver = await _payjoinStorage.getReceiverSession(endpoint);
    return ownReceiver != null && ownReceiver.walletId == _wallet.id;
  }

  Future<String> initReceiver(
    String address, {
    bool isTestnet = false,
    int retryCount = 0,
    bool shouldSaveRecipientAddress = false,
  }) async {
    // Hard guard: refuse to create or persist a receiver session when the
    // wallet has no spendable UTXOs. Without a receiver input the proposal
    // can never be finalized and the session would be marked unrecoverable
    // after wasting directory/OHTTP round-trips.
    if (!(await _wallet.isPayjoinAvailable)) {
      writePayjoinLog("Refusing to create payjoin receiver session: no spendable UTXOs available");
      throw StateError("Cannot start payjoin receiver: no spendable UTXOs available");
    }

    // Another call is already creating this address's session and shows it.
    if (!_creatingReceiverAddresses.add(address)) {
      return "";
    }
    try {
      final endpoint = await _createReceiverSession(
        address,
        retryCount: retryCount,
        shouldSaveRecipientAddress: shouldSaveRecipientAddress,
      );
      _waitingReceivers[endpoint] = (address: address, since: DateTime.now());
      return endpoint;
    } finally {
      _creatingReceiverAddresses.remove(address);
    }
  }

  Future<String> _createReceiverSession(
    String address, {
    required int retryCount,
    required bool shouldSaveRecipientAddress,
  }) async {
    if (retryCount > 0) {
      writePayjoinLog("Retrying initReceiver ${retryCount + 1} attempt");
    }

    await _eventStore.ensureOpen();

    // Stateless directory failover: each directory gets one full
    // relay-first key fetch (MailroomManager re-probes the whole relay
    // pool per fetch). Directories that fail are tracked in a local set
    // for THIS init only — nothing persists, so a later init re-probes
    // every directory fresh. When the set covers the configured pool,
    // chooseDirectory's StateError surfaces as
    // PayjoinDirectoryUnreachableError so callers can fall back to a plain
    // BIP21 URI.
    final attemptedDirectories = <String>{};
    while (true) {
      final String directory;
      try {
        directory = _mailroomManager.chooseDirectory(
          exclude: attemptedDirectories,
        );
      } on StateError {
        throw const PayjoinDirectoryUnreachableError();
      }
      try {
        final ohttpKeys = await _fetchOhttpKeys(directory);

        final receiver = pj.ReceiverBuilder(
          address: address,
          directory: directory,
          ohttpKeys: ohttpKeys,
        );
        final initialTransition = receiver.build();

        final ephemeral = _EphemeralReceiverPersister();
        final initialized = initialTransition.save(persister: ephemeral);

        final pjUri = initialized.pjUri();
        final pjEndpoint = pjUri.pjEndpoint();

        final durablePersister = PayjoinReceiverPersister(
          _eventStore,
          pjEndpoint,
        );
        for (final event in ephemeral.load()) {
          durablePersister.save(event);
        }

        await _payjoinStorage.insertReceiverSession(
          pjEndpoint,
          _wallet.id,
          recipientAddress: shouldSaveRecipientAddress ? address : null,
        );

        return pjEndpoint;
      } catch (e) {
        // Key fetch burned every relay against this directory, or a
        // session-level error occurred — move to the next directory. The
        // relay pool needs no reset: MailroomManager keeps no failure
        // memory between fetches.
        writePayjoinLog(e.toString());
        attemptedDirectories.add(directory);
      }
    }
  }

  Future<void> spawnReceiver({
    required String pjEndpoint,
    required String address,
    bool isTestnet = false,
  }) async {
    if (_runningReceivers.containsKey(pjEndpoint) || !_resumingReceivers.add(pjEndpoint)) {
      return;
    }
    try {
      await _eventStore.ensureOpen();

      // The event log persisted by initReceiver is non-empty, so the worker
      // always takes the replay path — no new directory/OHTTP keys are
      // needed. Fetching them here would only add a failure point that
      // leaves the persisted session without a polling worker.
      _payjoinStorage.markReceiverSessionWaiting(pjEndpoint).ignore();

      final worker = _startReceiverWorker(
        pjEndpoint,
        PayjoinReceiverPersister(_eventStore, pjEndpoint),
        address,
      );
      unawaited(_driveReceiverToCompletion(worker, pjEndpoint));
    } catch (e) {
      _waitingReceivers.remove(pjEndpoint);
      writePayjoinLog("[ERROR] Receiver($pjEndpoint) $e");
    } finally {
      _resumingReceivers.remove(pjEndpoint);
    }
  }

  /// The endpoint of [address]'s receiver session that hasn't received a
  /// proposal yet and started less than [_receiverReuseWindow] ago, so its
  /// payment request can be shown again.
  String? waitingReceiverEndpoint(String address) {
    final reusableSince = DateTime.now().subtract(_receiverReuseWindow);
    for (final MapEntry(key: endpoint, value: waiting) in _waitingReceivers.entries) {
      if (waiting.address == address && waiting.since.isAfter(reusableSince)) {
        return endpoint;
      }
    }
    return null;
  }

  Future<void> cancelReceiver(String pjEndpoint) async {
    _waitingReceivers.remove(pjEndpoint);
    final worker = _runningReceivers.remove(pjEndpoint);
    worker?.cancel();
    worker?.dispose();
    // Persist the fallback tx (when the session progressed far enough) so
    // the user can still broadcast it after cancellation.
    await _tryExtractReceiverFallback(pjEndpoint);
    // Explicit user action — this is the only place a receiver session
    // gets the terminal `cancelled` status.
    await _payjoinStorage.markReceiverSessionCancelled(pjEndpoint);
    writePayjoinLog("Receiver($pjEndpoint) Cancelled");
  }

  /// Re-spawns a receiver worker from its persisted event log so polling and
  /// proposal processing continue after a wallet switch / app restart.
  ///
  /// Idempotent: skips when a worker is already running for [endpoint], or
  /// when there are no events to replay.
  Future<void> _maybeResumeReceiverWorker(String endpoint, String? address) async {
    if (_runningReceivers.containsKey(endpoint) || !_resumingReceivers.add(endpoint)) {
      return;
    }
    try {
      final session = await _payjoinStorage.getReceiverSession(endpoint);
      if (session == null) {
        return;
      }

      await _eventStore.ensureOpen();
      final persister = PayjoinReceiverPersister(_eventStore, endpoint);
      if (persister.load().isEmpty) {
        return;
      }

      final worker = _startReceiverWorker(endpoint, persister, address);
      writePayjoinLog("Receiver($endpoint) resuming worker from event log");

      unawaited(_driveReceiverToCompletion(worker, endpoint));
    } finally {
      _resumingReceivers.remove(endpoint);
    }
  }

  /// Builds a receiver worker that continues [endpoint]'s session from its
  /// persisted event log and registers it as the endpoint's running worker.
  /// It adds and signs coins only from the account of the session's
  /// [address], whichever account is selected later.
  PayjoinReceiverWorker _startReceiverWorker(
    String endpoint,
    PayjoinReceiverPersister persister,
    String? address,
  ) {
    final accountIndex = _accountOf(address);
    final worker = PayjoinReceiverWorker(
      mailroomManager: _mailroomManager,
      getCandidateUtxos: () => _receiverCandidateUtxos(endpoint, accountIndex),
      getSigningUtxos: () =>
          _wallet.getUtxoWithPrivateKeys(confirmedOnly: true, accountIndex: accountIndex),
      onInputsContributed: (outpoints) => _reserveReceiverInputs(endpoint, outpoints),
      isMineChecker: (scriptBytes) {
        final script = Script.fromRaw(byteData: scriptBytes);
        return _wallet.isMine(script);
      },
      isOutpointOwned: (txid, vout) =>
          _wallet.unspentCoins.any((u) => u.hash == txid && u.vout == vout),
      getMaxFeeRateSatPerVb: _receiverMaxFeeRateSatPerVb,
      directory: endpoint,
      persister: persister,
      onProposalReceived: () async {
        _waitingReceivers.remove(endpoint);
        await _payjoinStorage.markReceiverSessionInProgress(endpoint);
        // Sender's original PSBT is now in the event log.  Extract the
        // receiver's output amount so the dashboard displays a real value
        // instead of 0 during the processing window, and store the sender's
        // original PSBT so fallback broadcast is offered like the sender.
        await _tryProcessOriginalPayloadFromEvents(endpoint);
      },
    );
    _runningReceivers[endpoint] = worker;
    return worker;
  }

  int? _accountOf(String? address) {
    for (final record in _wallet.walletAddresses.allAddresses) {
      if (record.address == address) {
        return record.accountIndex;
      }
    }
    return null;
  }

  /// Confirmed spendable coins of [accountIndex], minus those another receiver
  /// session put into a proposal that can still be broadcast.
  Future<List<UtxoWithPrivateKey>> _receiverCandidateUtxos(
    String endpoint,
    int? accountIndex,
  ) async {
    final released = await _payjoinStorage.readReleasedReceivers(_receiverReservations.keys);
    var utxos = await _wallet.getUtxoWithPrivateKeys(confirmedOnly: true, accountIndex: accountIndex);
    if (utxos.isEmpty) {
      await _wallet.updateAllUnspents();
      utxos = await _wallet.getUtxoWithPrivateKeys(confirmedOnly: true, accountIndex: accountIndex);
    }

    final reservedSince = DateTime.now().subtract(_reservationLifetime);
    _receiverReservations.removeWhere(
      (key, reservation) => released.contains(key) || reservation.at.isBefore(reservedSince),
    );
    final reserved = {
      for (final MapEntry(:key, :value) in _receiverReservations.entries)
        if (key != endpoint) ...value.outpoints,
    };
    // Candidates arrive in wallet scan order (address, then age), which is
    // predictable; shuffle so the receiver's input choice can't mirror it.
    return utxos
        .where((utxo) => !reserved.contains("${utxo.utxo.txHash}:${utxo.utxo.vout}"))
        .toList()
      ..shuffle(Random.secure());
  }

  void _reserveReceiverInputs(String endpoint, Set<String> outpoints) {
    final at = DateTime.now();
    _receiverReservations[endpoint] = (outpoints: outpoints, at: at);
    unawaited(
      _payjoinStorage.reserveReceiverInputs(endpoint, outpoints, at).catchError(
            (Object e) => writePayjoinLog("[WARNING] Receiver($endpoint) reserving inputs: $e"),
          ),
    );
  }

  Future<void> _driveReceiverToCompletion(
    PayjoinReceiverWorker worker,
    String endpoint,
  ) async {
    try {
      final psbt = await worker.resume();
      writePayjoinLog("Receiver($endpoint) proposalSent len=${psbt.length}");

      // The worker was cancelled (cancelReceiver / cancelAllReceivers) or
      // replaced while its proposal post was finishing. Don't overwrite the
      // status the canceller set; a later resume completes the session from
      // its Monitor state.
      if (!identical(_runningReceivers[endpoint], worker)) {
        writePayjoinLog("Receiver($endpoint) worker no longer active; status unchanged");
        return;
      }

      String txId = "";
      String netAmount = "0";
      try {
        // Known limitation: the proposal PSBT is not finalized (the
        // sender's signatures are stripped), so this unsigned-tx txid is
        // final only for native-segwit/taproot inputs. With nested-segwit
        // or legacy inputs the broadcast txid will differ once the sender
        // finalizes; classifyNewTx backfills the real txid by
        // recipient-address match when the transaction appears.
        txId = getTxIdFromPsbtV0(psbt);
      } catch (e) {
        writePayjoinLog("[WARNING] Receiver($endpoint) txId extraction: $e");
      }
      try {
        netAmount = getReceiverNetAmountFromPsbt(psbt, _wallet);
      } catch (e) {
        writePayjoinLog("[WARNING] Receiver($endpoint) netAmount calc: $e");
      }
      // Keep a fallback PSBT on the session so the user can
      // fallback-broadcast if the sender drops off after the proposal is
      // posted. Only the sender's original PSBT is broadcastable — the
      // proposal PSBT has the sender's signature stripped, so it must
      // never be stored as the fallback. Extract the original
      // synchronously from the event log instead of racing with the
      // unawaited onProposalReceived handler.
      final senderOriginal = _senderOriginalPsbtFromEvents(endpoint);
      if (senderOriginal != null) {
        await _payjoinStorage.mutateReceiver(endpoint, (session) {
          if ((session.originalPsbt ?? "").isEmpty) {
            session.originalPsbt = senderOriginal;
          }
        });
      }
      await _payjoinStorage.markReceiverSessionComplete(endpoint, txId, netAmount);
    } on pj.ReceiverReplayException catch (e) {
      if (e.isExpired()) {
        await _payjoinStorage.markReceiverSessionUnrecoverable(
          endpoint,
          "Session expired before completing",
        );
      } else {
        writePayjoinLog("[ERROR] Receiver($endpoint) $e");
      }
    } on UnrecoverableError catch (e) {
      writePayjoinLog("[ERROR] Receiver($endpoint) unrecoverable: $e");
      await _payjoinStorage.markReceiverSessionUnrecoverable(endpoint, e.message);
    } catch (e) {
      writePayjoinLog("[ERROR] Receiver($endpoint) $e");
      // Don't mark unrecoverable: the directory session is independent of the
      // local worker.  A transient error here (FFI panic, metadata parse
      // failure) shouldn't prevent the session from being visible in the UI or
      // resumable on the next launch.  The resumeSessions() expiry check
      // cleans up sessions that are genuinely dead.
    } finally {
      _removeReceiverWorker(endpoint, worker);
    }
  }

  /// Disposes [worker] and unregisters it, unless a newer worker has
  /// already replaced it under [endpoint].
  void _removeReceiverWorker(String endpoint, PayjoinReceiverWorker worker) {
    if (identical(_runningReceivers[endpoint], worker)) {
      _runningReceivers.remove(endpoint);
      _waitingReceivers.remove(endpoint);
    }
    worker.dispose();
  }

  /// Spawns a sender worker that drives the session from its persisted event
  /// log: right after [initSender] created it, or to continue after a wallet
  /// switch / app restart.
  ///
  /// Idempotent: skips when a worker is already running for [endpoint], or
  /// when the session has no original PSBT / no events to replay.
  Future<void> _maybeResumeSenderWorker(String endpoint) async {
    if (_runningSenders.containsKey(endpoint) || !_resumingSenders.add(endpoint)) {
      return;
    }

    try {
        final session = await _payjoinStorage.getSenderSession(endpoint);
        if (session == null) {
          return;
        }
        final originalPsbt = session.originalPsbt;
        if (originalPsbt == null || originalPsbt.isEmpty) {
          return;
        }

        await _eventStore.ensureOpen();
        final persister = PayjoinSenderPersister(_eventStore, endpoint);
        if (persister.load().isEmpty) {
          return;
        }

      final worker = PayjoinSenderWorker(
        mailroomManager: _mailroomManager,
        persister: persister,
        directory: endpoint,
      );
      _runningSenders[endpoint] = worker;
      writePayjoinLog("Sender($endpoint) resuming worker from event log");

      // Drive in the background; replay path ignores the original PSBT.
      unawaited(_driveSenderToCompletion(worker, endpoint));
    } finally {
      _resumingSenders.remove(endpoint);
    }
  }

  Future<void> _driveSenderToCompletion(
    PayjoinSenderWorker worker,
    String endpoint,
  ) async {
    try {
      final proposalPsbt = await worker.resume();
      writePayjoinLog("Sender($endpoint) proposedPSBT len=${proposalPsbt.length}");

      if (!identical(_runningSenders[endpoint], worker)) {
        writePayjoinLog("Sender($endpoint) worker no longer active; not broadcasting");
        return;
      }

      final utxos = await _wallet.getUtxoWithPrivateKeys();
      writePayjoinLog(
        "Sender($endpoint) utxos=${utxos.length}; types=${utxos.map((u) => u.utxo.scriptType.value).toList()}",
      );
      final finalizedPsbt = await _wallet.signPsbt(proposalPsbt, utxos);

      // Txid from the finalized bytes commitPsbt broadcasts, not the
      // unsigned tx (nested-segwit/legacy scriptSigs change it).
      final txId = await _wallet.commitPsbt(finalizedPsbt);
      writePayjoinLog("Sender($endpoint) broadcast: $txId");
      await _payjoinStorage.markSenderSessionComplete(endpoint, txId);
    } on PayjoinSenderCancelledException {
      // Cancellation status is set explicitly by cancelSender() (user
      // action) or implies an administrative shutdown — never infer a
      // cancel here, the worker exception can't distinguish the two.
      writePayjoinLog("Sender($endpoint) worker cancelled; status unchanged");
    } on PayjoinSenderFallbackAvailableException catch (e) {
      writePayjoinLog(
        "Sender($endpoint) fallback required by replayed state (len=${e.fallbackTx.length})",
      );
      await _payjoinStorage.markSenderSessionUnrecoverable(
        endpoint,
        "Fallback transaction ready to broadcast",
      );
    } on pj.SenderReplayException catch (e) {
      await _payjoinStorage.markSenderSessionUnrecoverable(
        endpoint,
        e.isExpired() ? "Session expired before completing" : e.toString(),
      );
    } catch (e, s) {
      writePayjoinLog("[ERROR] Sender($endpoint) $e\n$s");
      await _payjoinStorage.markSenderSessionUnrecoverable(endpoint, e.toString());
    } finally {
      _removeSenderWorker(endpoint, worker);
    }
  }

  /// Disposes [worker] and unregisters it, unless a newer worker has
  /// already replaced it under [endpoint].
  void _removeSenderWorker(String endpoint, PayjoinSenderWorker worker) {
    if (identical(_runningSenders[endpoint], worker)) {
      _runningSenders.remove(endpoint);
    }
    worker.dispose();
  }

  /// Parses the first [RetrievedOriginalPayload] event from the receiver
  /// event log and:
  ///
  /// 1. Stores the sender's original PSBT into [PayjoinSession.originalPsbt]
  ///    so the receiver gets the same fallback-broadcast affordance as the
  ///    sender (whose original PSBT is stored at session creation).
  /// 2. Sums the output amounts that belong to this wallet and writes the
  ///    total into [PayjoinSession.rawAmount] so the dashboard displays a
  ///    real value instead of 0 during the processing window.
  Future<void> _tryProcessOriginalPayloadFromEvents(String sessionId) async {
    try {
      await _eventStore.ensureOpen();
      final events = _eventStore.loadReceiver(sessionId);
      for (final event in events) {
        final map = jsonDecode(event);
        final payload = map["RetrievedOriginalPayload"];
        if (payload == null) {
          continue;
        }
        final psbtNode = payload["original"]?["psbt"];
        if (psbtNode == null) {
          continue;
        }

        // Serialized shape: { "psbt": "<base64>", "unsigned_tx": {...} }.
        // Tolerate a bare base64 string as well.
        final String? psbtBase64;
        final List? outputs;
        if (psbtNode is Map) {
          psbtBase64 = psbtNode["psbt"] as String?;
          outputs = psbtNode["unsigned_tx"]?["output"] as List?;
        } else if (psbtNode is String) {
          psbtBase64 = psbtNode;
          outputs = null;
        } else {
          continue;
        }

        // The amount sum needs parsed outputs, but the PSBT store does not:
        // a missing/empty `unsigned_tx` must never block storing the only
        // broadcastable fallback.
        int? total;
        if (outputs != null && outputs.isNotEmpty) {
          int sum = 0;
          for (final output in outputs) {
            sum += _ownedTxOutValue(output);
          }
          if (sum > 0) {
            total = sum;
          }
        }
        final hasPsbt = psbtBase64 != null && psbtBase64.isNotEmpty;
        if (total == null && !hasPsbt) {
          continue;
        }

        await _payjoinStorage.mutateReceiver(sessionId, (session) {
          if (total != null && (session.rawAmount == null || session.rawAmount == "0")) {
            session.rawAmount = total.toString();
            writePayjoinLog(
              "Receiver($sessionId) amount=$total sats "
              "(from RetrievedOriginalPayload)",
            );
          }

          // The sender's original PSBT doubles as the receiver's fallback
          // transaction (broadcasting it settles the original, non-payjoin
          // payment). Store it as soon as the payload arrives so the UI can
          // offer fallback broadcast while the session is still in progress.
          if (hasPsbt && (session.originalPsbt ?? "").isEmpty) {
            session.originalPsbt = psbtBase64;
            writePayjoinLog(
              "Receiver($sessionId) fallback PSBT stored "
              "(len=${psbtBase64?.length ?? 0}, from RetrievedOriginalPayload)",
            );
          }
        });
        return; // Only process the first (earliest) match.
      }
    } catch (e) {
      writePayjoinLog(
        "[WARNING] Receiver($sessionId) process-original-payload: $e",
      );
    }
  }

  /// Returns the sender's original PSBT (base64) from the receiver event
  /// log's first [RetrievedOriginalPayload] event — the only transaction the
  /// receiver can validly fallback-broadcast — or null when unavailable.
  String? _senderOriginalPsbtFromEvents(String sessionId) {
    try {
      for (final event in _eventStore.loadReceiver(sessionId)) {
        final map = jsonDecode(event);
        final payload = map["RetrievedOriginalPayload"];
        if (payload == null) {
          continue;
        }
        final psbtNode = payload["original"]?["psbt"];
        if (psbtNode is Map) {
          final b64 = psbtNode["psbt"] as String?;
          if (b64 != null && b64.isNotEmpty) {
            return b64;
          }
        } else if (psbtNode is String && psbtNode.isNotEmpty) {
          return psbtNode;
        }
      }
    } catch (e) {
      writePayjoinLog("[WARNING] Receiver($sessionId) original-from-events: $e");
    }
    return null;
  }

  /// Net amount (sats, as a string) this wallet receives in the proposal the
  /// receiver posted, read from the last [FinalizedProposal] event in the
  /// receiver event log: owned outputs minus owned inputs, the same as
  /// [getReceiverNetAmountFromPsbt] on the PSBT the worker returns.
  ///
  /// Events hold the PSBT as rust-bitcoin's serde JSON, not base64:
  /// `unsigned_tx.output[i]` and `inputs[i].witness_utxo` are both
  /// `{value, script_pubkey}`. Returns null when there is no proposal event,
  /// it can't be parsed, or the net amount isn't positive.
  String? _receiverNetAmountFromEvents(String sessionId) {
    try {
      Map<dynamic, dynamic>? proposal;
      for (final event in _eventStore.loadReceiver(sessionId)) {
        final map = jsonDecode(event);
        if (map is Map && map["FinalizedProposal"] is Map) {
          proposal = map["FinalizedProposal"] as Map<dynamic, dynamic>;
        }
      }
      if (proposal == null) {
        return null;
      }
      var net = 0;
      for (final output in (proposal["unsigned_tx"]?["output"] as List?) ?? const []) {
        net += _ownedTxOutValue(output);
      }
      for (final input in (proposal["inputs"] as List?) ?? const []) {
        net -= _ownedTxOutValue(input is Map ? input["witness_utxo"] : null);
      }
      return net > 0 ? net.toString() : null;
    } catch (e) {
      writePayjoinLog("[WARNING] Receiver($sessionId) proposal-amount-from-events: $e");
      return null;
    }
  }

  /// Value of a serde-JSON `TxOut` (`{value, script_pubkey}`) if it pays this
  /// wallet, else 0.
  int _ownedTxOutValue(dynamic txOut) {
    if (txOut is! Map) {
      return 0;
    }
    final scriptPubkey = txOut["script_pubkey"];
    final value = txOut["value"];
    if (scriptPubkey is! String || scriptPubkey.isEmpty || value is! num) {
      return 0;
    }
    final script = Script.fromRaw(byteData: BytesUtils.fromHexString(scriptPubkey));
    return _wallet.isMine(script) ? value.toInt() : 0;
  }

  /// `cancel()` → `PendingFallback` → `fallbackTx()`, stores the raw
  /// transaction hex for later fallback broadcast.
  Future<void> _tryExtractReceiverFallback(String sessionId) async {
    try {
      await _eventStore.ensureOpen();
      final events = _eventStore.loadReceiver(sessionId);
      if (events.isEmpty) {
        return;
      }

      final persister = PayjoinReceiverPersister(_eventStore, sessionId);
      final replayResult = pj.replayReceiverEventLog(persister: persister);
      final state = replayResult.state();
      replayResult.dispose();

      await _storeReceiverFallback(sessionId, state, persister);
    } catch (e) {
      writePayjoinLog(
        "[WARNING] Receiver($sessionId) fallback extraction: $e",
      );
    }
  }

  /// Moves [state] to `PendingFallback` (see [_cancelToPendingFallback]) and
  /// stores its raw fallback transaction hex on the session.
  Future<void> _storeReceiverFallback(
    String sessionId,
    pj.ReceiveSession state,
    PayjoinReceiverPersister persister,
  ) async {
    // States that have progressed past UncheckedOriginalPayload have
    // fallback_tx available.  Earlier states (Initialized,
    // UncheckedOriginalPayload) do NOT — skip without persisting.
    final pending = _cancelToPendingFallback(state, persister);
    if (pending == null) {
      return;
    }

    try {
      final rawTxBytes = pending.fallbackTx();
      if (rawTxBytes.isNotEmpty) {
        await _payjoinStorage.storeReceiverPsbt(
          sessionId,
          "RAW:${BytesUtils.toHexString(rawTxBytes)}",
        );
      }
    } finally {
      pending.close();
    }
  }

  /// Calls `cancel()` on the inner FFI state when possible and returns the
  /// resulting [pj.ReceiverPendingFallback], or `null` if the state doesn't
  /// support it (terminal / too-early states).
  pj.ReceiverPendingFallback? _cancelToPendingFallback(
    pj.ReceiveSession state,
    PayjoinReceiverPersister persister,
  ) {
    // States that DON'T have a fallback tx (per the Rust lib).
    if (state is pj.InitializedReceiveSession) {
      return null;
    }
    if (state is pj.UncheckedOriginalPayloadReceiveSession) {
      return null;
    }
    if (state is pj.ClosedReceiveSession) {
      return null;
    }

    // HasReplyableException — cancel() returns CancelTransition.
    if (state is pj.HasReplyableExceptionReceiveSession) {
      final transition = state.inner.cancel();
      return transition.save(persister: persister);
    }

    // Already in PendingFallback — just extract the inner fallback.
    if (state is pj.ReceiverPendingFallbackReceiveSession) {
      return state.inner;
    }

    // All remaining intermediate states expose cancel() on their inner type.
    // Dispatch by type to reach the inner FFI object.
    pj.ReceiverPendingFallback? pending;
    void saveCancel(pj.CancelTransition t) {
      pending = t.save(persister: persister);
    }

    if (state is pj.MaybeInputsOwnedReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.MaybeInputsSeenReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.OutputsUnknownReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.WantsOutputsReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.WantsInputsReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.WantsFeeRangeReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.ProvisionalProposalReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.PayjoinProposalReceiveSession) {
      saveCancel(state.inner.cancel());
    } else if (state is pj.MonitorReceiveSession) {
      saveCancel(state.inner.cancel());
    }

    return pending;
  }

  void cancelAllReceivers() {
    for (final worker in _runningReceivers.values) {
      worker.cancel();
      worker.dispose();
    }
    _runningReceivers.clear();
    _waitingReceivers.clear();
    _resumingReceivers.clear();
  }

  void cancelSender(String pjUri) {
    final worker = _runningSenders.remove(pjUri);
    worker?.cancel();
    worker?.dispose();
    _resumingSenders.remove(pjUri);
    // Explicit user action — mark directly instead of relying on the
    // worker's cancellation exception (which can't distinguish a user
    // cancel from an administrative shutdown, and never fires when no
    // worker is running).
    unawaited(_payjoinStorage.markSenderSessionCancelled(pjUri));
    writePayjoinLog("Sender($pjUri) Cancelled via cancelSender");
  }

  Future<void> fallbackBroadcast(String endpoint) async {
    await _eventStore.ensureOpen();
    final session = await _payjoinStorage.getSessionByEndpoint(endpoint);
    final data = session?.originalPsbt;
    if (data == null || data.isEmpty) {
      writePayjoinLog("Fallback($endpoint) no stored PSBT");
      throw const PayjoinSessionError("No fallback PSBT available");
    }

    final isSender = session!.isSenderSession;

    if (isSender) {
      await _payjoinStorage.markSenderSessionFallback(endpoint);
      cancelSender(endpoint);
    } else if (session.status != PayjoinSessionStatus.success.name) {
      // Only cancel live sessions — a `success` receiver session (proposal
      // posted, awaiting the sender's broadcast) must not be downgraded.
      await cancelReceiver(endpoint);
    }

    // The receiver's true fallback is the sender's ORIGINAL transaction —
    // fully signed, pays the original amount. A stored proposal PSBT can't
    // be broadcast (the sender's signature is stripped), so prefer the
    // original extracted from the event log whenever it's available.
    var fallbackData = data;
    if (!isSender && !fallbackData.startsWith("RAW:")) {
      final original = _senderOriginalPsbtFromEvents(endpoint);
      if (original != null) {
        fallbackData = original;
      }
    }

    try {
      if (fallbackData.startsWith("RAW:")) {
        // Fallback from PendingFallback — data is a hex-encoded raw Bitcoin
        // transaction (fully signed, no PSBT wrapping).
        final rawTxHex = normalizeRawTxHex(fallbackData.substring(4));
        writePayjoinLog("Fallback($endpoint) broadcasting raw tx ($rawTxHex)");
        final btcTx = BtcTransaction.fromRaw(rawTxHex);
        // Txid from the raw bytes: the parsed transaction loses the witness
        // of nested-segwit inputs and hashes a wrong locktime.
        final txId = parseRawTransaction(rawTxHex)?.txId ?? btcTx.txId();

        // Compute receiver's total from wallet-matching outputs.
        String amount = "0";
        if (!isSender) {
          int total = 0;
          for (final output in btcTx.outputs) {
            if (_wallet.isMine(output.scriptPubKey)) {
              total += output.amount.toInt();
            }
          }
          amount = total.toString();
        }

        await PendingBitcoinTransaction(
          btcTx,
          _wallet.type,
          accountIndex: _wallet.hasAccountsSupport ? _wallet.currentAccountIndex : null,
          electrumClient: _wallet.electrumClient,
          amount: Money.zero(_wallet.currency),
          fee: Money.zero(_wallet.currency),
          feeRate: "",
          network: _wallet.network,
          hasChange: true,
          hexOverride: rawTxHex,
          isViewOnly: false,
        ).commit();
        if (isSender) {
          await _payjoinStorage.markSenderSessionComplete(
            endpoint,
            txId,
            usedFallback: true,
          );
        } else {
          await _payjoinStorage.markReceiverSessionComplete(
            endpoint,
            txId,
            amount,
            usedFallback: true,
          );
        }
        writePayjoinLog("Fallback($endpoint) broadcast tx $txId");
      } else {
        // Standard PSBT fallback (sender original PSBT or receiver proposal PSBT)
        writePayjoinLog("Fallback($endpoint) broadcasting PSBT");
        final txId = await _wallet.commitPsbt(fallbackData);
        if (isSender) {
          await _payjoinStorage.markSenderSessionComplete(
            endpoint,
            txId,
            usedFallback: true,
          );
        } else {
          final amount = getReceiverNetAmountFromPsbt(fallbackData, _wallet);
          await _payjoinStorage.markReceiverSessionComplete(
            endpoint,
            txId,
            amount,
            usedFallback: true,
          );
        }
        writePayjoinLog("Fallback($endpoint) broadcast tx $txId");
      }
    } catch (e) {
      writePayjoinLog("[ERROR] Fallback($endpoint) $e");
      if (isSender) {
        await _payjoinStorage.markSenderSessionFallbackFailed(endpoint, e.toString());
      }
      rethrow;
    }
  }

  Future<bool> hasActiveReceiverSession(String walletId) =>
      _payjoinStorage.hasActiveReceiverSession(walletId);

  Future<PayjoinSession?> sessionForTxId(String txId) =>
      _payjoinStorage.getSessionByTxId(txId, walletId: _wallet.id);

  Future<PayjoinSession?> sessionForStoredTx(String txId, int confirmations) async {
    final session = await sessionForTxId(txId);
    final receiver = session?.receiver;
    if (session != null && !session.isSenderSession && receiver != null && confirmations > 0) {
      await _tryCloseReceiver(receiver, txId);
    }
    return session;
  }

  Future<PayjoinSession?> classifyNewTx(
    String txId,
    String txHex,
    int confirmations,
    List<String> outputAddresses,
  ) async {
    final direct = await sessionForTxId(txId);
    if (direct != null) {
      final receiver = direct.receiver;
      if (!direct.isSenderSession && receiver != null && confirmations > 0) {
        await _tryCloseReceiver(receiver, txId, txHex: txHex, confirmations: confirmations);
      }
      return direct;
    }

    final fallback = await _detectFallback(txId);
    if (fallback != null) {
      return fallback;
    }

    if (txHex.isNotEmpty) {
      final classified = await _classifyAgainstReceivers(txId, txHex, confirmations);
      if (classified != null) {
        return classified;
      }
    }

    final matched = await _payjoinStorage.findReceiverSessionByRecipientAddress(
      _wallet.id,
      outputAddresses.toSet(),
    );
    final receiver = matched?.receiver;
    if (matched == null || receiver == null) {
      return null;
    }
    await _payjoinStorage.mutateReceiver(receiver, (session) {
      session
        ..status = PayjoinSessionStatus.success.name
        ..txId = txId;
    });
    writePayjoinLog("Receiver($receiver) backfilled txId=$txId via output-address match");
    return _payjoinStorage.getSessionByEndpoint(receiver);
  }

  /// Returns the session whose original transaction is [txId] after
  /// marking it as completed by fallback, or null when [txId] is no
  /// session's original.
  Future<PayjoinSession?> _detectFallback(String txId) async {
    await (_originalTxIdBackfill ??= _payjoinStorage.backfillOriginalTxIds(_wallet.id).catchError(
          (Object e) => writePayjoinLog("[WARNING] Original txid backfill: $e"),
        ));
    for (final session in await _payjoinStorage.readFallbackCandidates(_wallet.id, txId)) {
      final endpoint = session.isSenderSession ? session.pjUri : session.receiver;
      if (endpoint == null) {
        continue;
      }
      final data = session.originalPsbt!;

      if (session.isSenderSession) {
        _runningSenders.remove(endpoint)
          ?..cancel()
          ..dispose();
        await _payjoinStorage.markSenderSessionComplete(endpoint, txId, usedFallback: true);
      } else {
        _runningReceivers.remove(endpoint)
          ?..cancel()
          ..dispose();
        var total = 0;
        for (final output in _originalTx(data)!.outputs) {
          if (_wallet.isMine(output.scriptPubKey)) {
            total += output.amount.toInt();
          }
        }
        await _payjoinStorage.markReceiverSessionComplete(
          endpoint,
          txId,
          total.toString(),
          usedFallback: true,
        );
      }
      writePayjoinLog("Fallback($endpoint) original transaction $txId seen in history");
      return _payjoinStorage.getSessionByEndpoint(endpoint);
    }
    return null;
  }

  BtcTransaction? _originalTx(String data) {
    try {
      return storedOriginalTransaction(data);
    } catch (e) {
      writePayjoinLog("[WARNING] Original tx parse: $e");
      return null;
    }
  }

  Future<String> generateExportData() async {
    final buf = StringBuffer();
    buf.writeln("=== Payjoin Session Data ===");
    buf.writeln("Generated: ${DateTime.now().toIso8601String()}");
    buf.writeln("");

    final allSessions = await _payjoinStorage.readAllSessions(_wallet.id);
    final eventsReady = _eventStore.isReady;
    for (final session in allSessions) {
      buf.writeln("--- Session ---");
      buf.writeln("Wallet: ${session.walletId}");
      buf.writeln(
        'Direction: ${session.isSenderSession ? "Sender (outgoing)" : "Receiver (incoming)"}',
      );
      buf.writeln("Status: ${session.status}");
      buf.writeln('URI: ${session.pjUri ?? "-"}');
      buf.writeln('Receiver: ${session.receiver ?? "-"}');
      buf.writeln('Sender: ${session.sender ?? "-"}');
      buf.writeln('Amount: ${session.rawAmount ?? "-"}');
      buf.writeln('TxID: ${session.txId ?? "-"}');
      buf.writeln("Used Fallback: ${session.usedFallback}");
      buf.writeln('Error: ${session.error ?? "-"}');

      if (eventsReady && session.isSenderSession && session.pjUri != null) {
        final events = _eventStore.loadSender(session.pjUri!);
        if (events.isNotEmpty) {
          buf.writeln("Protocol Events (Sender):");
          for (final event in events) {
            buf.writeln("  $event");
          }
        }
      } else if (eventsReady && session.receiver != null) {
        final events = _eventStore.loadReceiver(session.receiver!);
        if (events.isNotEmpty) {
          buf.writeln("Protocol Events (Receiver):");
          for (final event in events) {
            buf.writeln("  $event");
          }
        }
      }
      buf.writeln("");
    }

    buf.writeln("=== End Payjoin Session Data ===");
    return buf.toString();
  }

  void cleanupSessions() {
    cancelAllReceivers();
    for (final worker in _runningSenders.values) {
      worker.cancel();
      worker.dispose();
    }
    _runningSenders.clear();
    _resumingSenders.clear();
    _logSubscription?.cancel();
    _logStreamController.close();
  }
}

class _EphemeralReceiverPersister extends pj.JsonReceiverSessionPersister {
  final List<String> _events = [];

  @override
  void save(String event) => _events.add(event);

  @override
  List<String> load() => List.from(_events);

  @override
  void close() => _events.clear();
}
