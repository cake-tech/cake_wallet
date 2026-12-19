import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/bitcoin_amount_format.dart';
import "package:cw_bitcoin/electrum_wallet_exceptions.dart";
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/utils/proxy_socket/abstract.dart';
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:flutter/foundation.dart';
import 'package:rxdart/rxdart.dart';

enum ConnectionStatus { connected, disconnected, connecting, failed }

String jsonrpcparams(List<Object> params) {
  final _params = params.map((val) => '"${val.toString()}"').join(',');
  return '[$_params]';
}

String jsonrpc(
        {required String method,
        required List<Object> params,
        required int id,
        double version = 2.0}) =>
    '{"jsonrpc": "$version", "method": "$method", "id": "$id",  "params": ${json.encode(params)}}\n';

class SocketTask {
  SocketTask({required this.isSubscription, this.completer, this.subject});

  final Completer<dynamic>? completer;
  final BehaviorSubject<dynamic>? subject;
  final bool isSubscription;
}

class ElectrumClient {
  ElectrumClient()
      : _id = 0,
        _tasks = {},
        _errors = {},
        unterminatedString = '';

  static const connectionTimeout = Duration(seconds: 5);
  static const aliveTimerDuration = Duration(seconds: 5);

  bool get isConnected => socket != null && socket?.isClosed == false;
  ProxySocket? socket;
  void Function(ConnectionStatus)? onConnectionStatusChange;
  // pivx: a chunk that ends no line is a reply still downloading, which no
  // completed call shows.
  void Function()? onPartialLine;
  int _id;
  final Map<String, SocketTask> _tasks;
  final Map<String, int> _batchSizes = {};
  Map<String, SocketTask> get tasks => _tasks;
  final Map<String, String> _errors;
  Timer? _aliveTimer;
  String unterminatedString;

  // Bumped by every connect() and close(). An attempt that is no longer the latest when its
  // socket arrives (node switch, reconnect, wallet closed) must not install it or report status.
  int _connectAttempt = 0;

  Uri? uri;
  bool? useSSL;

  Future<void> connectToUri(Uri uri, {bool? useSSL}) async {
    this.uri = uri;
    if (useSSL != null) {
      this.useSSL = useSSL;
    }
    await connect(host: uri.host, port: uri.port);
  }

  Future<void> connect({required String host, required int port}) async {
    final attempt = ++_connectAttempt;
    _setConnectionStatus(ConnectionStatus.connecting);

    // Reset internal state to ensure clean connection
    _resetInternalState();
    // The old socket's onDone is ignored once it is replaced, so its in-flight
    // calls must fail here or they hang.
    failPendingRequests();

    // Detach before closing: its onDone would otherwise still pass the
    // listener's identity check and tear down mid-redial.
    final previous = socket;
    socket = null;
    try {
      await previous?.close();
    } catch (_) {}
    if (attempt != _connectAttempt) {
      return;
    }

    final ssl = !(useSSL == false || (useSSL == null && uri.toString().contains("btc-electrum")));
    final ProxySocket newSocket;
    try {
      newSocket = await ProxyWrapper()
          .getSocksSocket(ssl, host, port, connectionTimeout: connectionTimeout);
    } catch (e) {
      printV("connect: $e");
      if (attempt != _connectAttempt) {
        return;
      }

      if (e is HandshakeException) {
        useSSL = !(useSSL ?? false);
      }

      // Always report it: "connecting" is not retried by the wallet, so a failure left
      // unreported keeps it on the spinner until the app is resumed or restarted.
      _setConnectionStatus(ConnectionStatus.failed);
      return;
    }

    if (attempt != _connectAttempt) {
      newSocket.destroy();
      return;
    }

    socket = newSocket;

    // use ping to determine actual connection status since we could've just not timed out yet:
    // _setConnectionStatus(ConnectionStatus.connected);
    // Large responses span TCP packets and can split a multibyte char, so decode
    // as a stream into a per-socket line buffer. unterminatedString belongs to _parseResponse.
    // Only a chunk holding a newline flushes lineBuffer, so a multi-MB reply is
    // copied once, not once per packet.
    final lineBuffer = StringBuffer();
    final decoded = StringBuffer();
    final utf8Sink = const Utf8Decoder(allowMalformed: true)
        .startChunkedConversion(StringConversionSink.fromStringSink(decoded));
    newSocket.listen(
      (Uint8List event) {
        // A replaced socket's late reply must not complete a same-id request of the new session.
        if (!identical(socket, newSocket)) {
          return;
        }
        try {
          utf8Sink.add(event);
          final chunk = decoded.toString();
          decoded.clear();
          final end = chunk.lastIndexOf('\n');
          if (end < 0) {
            lineBuffer.write(chunk);
            onPartialLine?.call();
            return;
          }
          lineBuffer.write(chunk.substring(0, end));
          final lines = lineBuffer.toString().split('\n');
          lineBuffer
            ..clear()
            ..write(chunk.substring(end + 1));
          for (final line in lines) {
            if (line.isNotEmpty) _parseResponse(line);
          }
        } catch (e) {
          printV("socket.listen: $e");
        }
      },
      onError: (Object error) {
        // A replaced socket's late error/close must not tear down its successor.
        if (!identical(socket, newSocket)) {
          return;
        }
        final errorMsg = error.toString();
        printV(errorMsg);
        unterminatedString = '';
        socket?.destroy();
        socket = null;
        _setConnectionStatus(ConnectionStatus.disconnected);
      },
      onDone: () {
        printV("SOCKET CLOSED!!!!!");
        if (!identical(socket, newSocket)) {
          return;
        }
        // A peer close leaves isClosed false, so _setConnectionStatus skips
        // teardown: flush a last reply sent without '\n', then fail the rest.
        try {
          utf8Sink.close();
          final rest = '$lineBuffer$decoded';
          if (rest.isNotEmpty) _parseResponse(rest);
        } catch (_) {}
        unterminatedString = '';
        try {
          _setConnectionStatus(ConnectionStatus.disconnected);
          // A listener that redialed inside the call owns `socket` now.
          if (!identical(socket, newSocket)) return;
          socket?.destroy();
          socket = null;
          failPendingRequests();
        } catch (e) {
          printV("onDone: $e");
        }
      },
      cancelOnError: true,
    );

    keepAlive();
  }

  void _parseResponse(String message) {
    try {
      final response = json.decode(message);
      _handleResponse(response);
    } on FormatException catch (e) {
      final msg = e.message.toLowerCase();

      if (e.source is String) {
        unterminatedString += e.source as String;
      }

      if (msg.contains("not a subtype of type")) {
        unterminatedString += e.source as String;
        return;
      }

      if (isJSONStringCorrect(unterminatedString)) {
        final response = json.decode(unterminatedString);
        _handleResponse(response);
        unterminatedString = '';
      }
    } on TypeError catch (e) {
      if (!e.toString().contains('Map<String, Object>') &&
          !e.toString().contains('Map<String, dynamic>')) {
        return;
      }

      unterminatedString += message;

      if (isJSONStringCorrect(unterminatedString)) {
        final response = json.decode(unterminatedString);
        _handleResponse(response);
        // unterminatedString = null;
        unterminatedString = '';
      }
    } catch (e) {
      printV("parse $e");
    }
  }

  void keepAlive() {
    _aliveTimer?.cancel();
    _aliveTimer = Timer.periodic(aliveTimerDuration, (_) async => ping());
  }

  Future<void> ping() async {
    // The keep-alive timer outlives a dropped socket, and callWithTimeout returns null when there
    // is no socket, which must not count as a pong. A reply on a since-replaced socket says
    // nothing about the current one either.
    final pinged = socket;
    if (pinged == null || pinged.isClosed) {
      return;
    }

    try {
      await callWithTimeout(method: 'server.ping');
      if (identical(socket, pinged)) {
        _setConnectionStatus(ConnectionStatus.connected);
      }
    } catch (_) {
      if (identical(socket, pinged)) {
        _setConnectionStatus(ConnectionStatus.disconnected);
      }
    }
  }

  Future<List<String>> version() =>
      call(method: 'server.version', params: ["", "1.4"]).then((dynamic result) {
        if (result is List) {
          return result.map((dynamic val) => val.toString()).toList();
        }

        return [];
      });

  Future<Map<String, dynamic>> getBalance(String scriptHash, {bool throwOnError = false}) async {
    try {
      final result = await call(method: 'blockchain.scripthash.get_balance', params: [scriptHash]);
      if (result is Map<String, dynamic>) {
        return result;
      }

      if (throwOnError) {
        throw ElectrumResponseException('Invalid response format for getBalance');
      }

      return <String, dynamic>{};
    } catch (e) {
      if (throwOnError) {
        rethrow;
      }
      return <String, dynamic>{};
    }
  }

  Future<List<Map<String, dynamic>>> getHistory(String scriptHash) =>
      call(method: 'blockchain.scripthash.get_history', params: [scriptHash])
          .then((dynamic result) {
        if (result is List) {
          return result.map((dynamic val) {
            if (val is Map<String, dynamic>) {
              return val;
            }

            return <String, dynamic>{};
          }).toList();
        }

        return [];
      });

  Future<List<Map<String, dynamic>>?> getListUnspent(String scriptHash) async {
    final result = await call(method: 'blockchain.scripthash.listunspent', params: [scriptHash]);

    if (result is List) {
      return result.map((dynamic val) {
        if (val is Map<String, dynamic>) {
          return val;
        }

        return <String, dynamic>{};
      }).toList();
    }

    return null;
  }

  Future<List<Map<String, dynamic>>> getMempool(String scriptHash) =>
      call(method: 'blockchain.scripthash.get_mempool', params: [scriptHash])
          .then((dynamic result) {
        if (result is List) {
          return result.map((dynamic val) {
            if (val is Map<String, dynamic>) {
              return val;
            }

            return <String, dynamic>{};
          }).toList();
        }

        return [];
      });

  Future<dynamic> getTransaction({required String hash, required bool verbose}) async {
    try {
      final result = await callWithTimeout(
          method: 'blockchain.transaction.get', params: [hash, verbose], timeout: 10000);
      return result;
    } on RequestFailedTimeoutException catch (_) {
      return <String, dynamic>{};
    } catch (e) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> getTransactionVerbose({required String hash}) =>
      getTransaction(hash: hash, verbose: true).then((dynamic result) {
        if (result is Map<String, dynamic>) {
          return result;
        }

        return <String, dynamic>{};
      });

  Future<String> getTransactionHex({required String hash}) =>
      getTransaction(hash: hash, verbose: false).then((dynamic result) {
        if (result is String) {
          return result;
        }

        return '';
      });

  Future<Map<String, List<Map<String, dynamic>>>> getBatchHistory(
    List<String> scriptHashes, {
    int timeout = 10000,
  }) async {
    final paramsList = scriptHashes.map((h) => <Object>[h]).toList(growable: false);

    final batchResults = await callBatchWithTimeout(
      method: 'blockchain.scripthash.get_history',
      paramsList: paramsList,
      timeout: timeout,
    );

    final historyMap = <String, List<Map<String, dynamic>>>{};

    for (int i = 0; i < scriptHashes.length; i++) {
      final sh = scriptHashes[i];

      if (i >= batchResults.length) {
        historyMap[sh] = const [];
        continue;
      }

      final result = batchResults[i];

      if (result is List) {
        historyMap[sh] = result
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
            .cast<Map<String, dynamic>>()
            .toList();
      } else {
        historyMap[sh] = const [];
      }
    }

    return historyMap;
  }

  Future<Map<String, List<Map<String, dynamic>>>> getBatchUnspent(
    List<String> scriptHashes, {
    int timeout = 10000,
  }) async {
    final paramsList = scriptHashes.map((h) => <Object>[h]).toList(growable: false);

    final batchResults = await callBatchWithTimeout(
      method: 'blockchain.scripthash.listunspent',
      paramsList: paramsList,
      timeout: timeout,
    );

    final unspentMap = <String, List<Map<String, dynamic>>>{};

    // prevents clearing unspents on an incomplete/broken fetch
    if (batchResults.length != scriptHashes.length) {
      return unspentMap;
    }

    for (int i = 0; i < scriptHashes.length; i++) {
      final result = batchResults[i];

      if (result is List) {
        unspentMap[scriptHashes[i]] = result
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
            .cast<Map<String, dynamic>>()
            .toList();
      }
    }

    return unspentMap;
  }

  Future<Map<String, Map<String, dynamic>>> getBatchBalance(
    List<String> scriptHashes, {
    int timeout = 10000,
    bool keepIndexes = false,
  }) async {
    final paramsList = scriptHashes.map((h) => <Object>[h]).toList(growable: false);

    final batchResults = await callBatchWithTimeout(
      method: 'blockchain.scripthash.get_balance',
      paramsList: paramsList,
      timeout: timeout,
      keepIndexes: keepIndexes,
    );

    final balanceMap = <String, Map<String, dynamic>>{};

    for (int i = 0; i < scriptHashes.length; i++) {
      final sh = scriptHashes[i];

      if (i >= batchResults.length) {
        balanceMap[sh] = <String, dynamic>{};
        continue;
      }

      final result = batchResults[i];

      if (result is Map<String, dynamic>) {
        balanceMap[sh] = result;
      } else if (result is Map) {
        balanceMap[sh] = Map<String, dynamic>.from(result);
      } else {
        balanceMap[sh] = <String, dynamic>{};
      }
    }

    return balanceMap;
  }

  Future<Map<String, Map<String, dynamic>>> getBatchTransactionVerbose(
    List<String> hashes, {
    int timeout = 10000,
  }) async {
    final result = <String, Map<String, dynamic>>{};
    if (hashes.isEmpty) return result;

    final paramsList = hashes.map((h) => <Object>[h, true]).toList(growable: false);
    final batchResults = await callBatchWithTimeout(
      method: 'blockchain.transaction.get',
      paramsList: paramsList,
      timeout: timeout,
    );

    for (var i = 0; i < hashes.length; i++) {
      final txid = hashes[i];
      final r = (i < batchResults.length) ? batchResults[i] : null;
      if (r is Map<String, dynamic>) {
        result[txid] = r;
      } else {
        result[txid] = <String, dynamic>{};
      }
    }

    return result;
  }

  Future<Map<String, String?>> getBatchTransactionHex(
    List<String> hashes, {
    int timeout = 10000,
  }) async {
    final result = <String, String?>{};
    if (hashes.isEmpty) return result;

    final paramsList = hashes.map((h) => <Object>[h]).toList(growable: false);
    final batchResults = await callBatchWithTimeout(
      method: 'blockchain.transaction.get',
      paramsList: paramsList,
      timeout: timeout,
    );

    for (var i = 0; i < hashes.length; i++) {
      final txid = hashes[i];
      final r = (i < batchResults.length) ? batchResults[i] : null;
      if (r is String && r.isNotEmpty) {
        result[txid] = r;
      } else {
        result[txid] = null;
      }
    }

    return result;
  }

  /// [keepIndexes]: result i always answers request i, a missing item is a
  /// null hole. Off keeps the compacted list other wallets rely on.
  Future<List<dynamic>> callBatchWithTimeout({
    required String method,
    required List<List<Object>> paramsList,
    int timeout = 10000,
    bool keepIndexes = false,
  }) async {
    if (!isConnected) return [];

    final completer = Completer<List<dynamic>>();
    final int batchBaseId = _id += 1;
    final String internalBatchKey = "batch_$batchBaseId";

    // Build the Batch Array
    final List<Map<String, dynamic>> batchPayload = [];
    for (int i = 0; i < paramsList.length; i++) {
      batchPayload.add(
          {"jsonrpc": "2.0", "method": method, "params": paramsList[i], "id": "$batchBaseId-$i"});
    }

    // Register the task
    _tasks[internalBatchKey] = SocketTask(completer: completer, isSubscription: false);
    if (keepIndexes) _batchSizes[internalBatchKey] = paramsList.length;

    // Write to socket
    _writeRegistered(internalBatchKey, json.encode(batchPayload) + "\n");

    // Timeout Logic
    Timer(Duration(milliseconds: timeout), () {
      if (!completer.isCompleted) {
        if (identical(_tasks[internalBatchKey]?.completer, completer)) {
          _tasks.remove(internalBatchKey);
          _batchSizes.remove(internalBatchKey);
        }
        completer.completeError(RequestFailedTimeoutException("BATCH_$method", batchBaseId));
      }
    });

    return completer.future;
  }

  Future<String> broadcastTransaction(
          {required String transactionRaw,
          BasedUtxoNetwork? network,
          Function(int)? idCallback}) async =>
      call(
              method: 'blockchain.transaction.broadcast',
              params: [transactionRaw],
              idCallback: idCallback)
          .then((dynamic result) {
        if (result is String) {
          return result;
        }

        return '';
      });

  Future<Map<String, dynamic>> getMerkle({required String hash, required int height}) async =>
      await call(method: 'blockchain.transaction.get_merkle', params: [hash, height])
          as Map<String, dynamic>;

  Future<Map<String, dynamic>> getHeader({required int height}) async =>
      await call(method: 'blockchain.block.get_header', params: [height]) as Map<String, dynamic>;

  BehaviorSubject<Object>? tweaksSubscribe({required int height, required int count}) {
    return subscribe<Object>(
      id: 'blockchain.tweaks.subscribe',
      method: 'blockchain.tweaks.subscribe',
      params: [height, count, false],
    );
  }

  Future<dynamic> getTweaks({required int height}) async =>
      await callWithTimeout(method: 'blockchain.tweaks.subscribe', params: [height, 1, false]);

  Future<double> estimatefee({required int p}) =>
      call(method: 'blockchain.estimatefee', params: [p]).then((dynamic result) {
        if (result is double) {
          return result;
        }

        if (result is String) {
          return double.parse(result);
        }

        return 0;
      });

  Future<List<List<int>>> feeHistogram() =>
      call(method: 'mempool.get_fee_histogram').then((dynamic result) {
        if (result is List) {
          // return result.map((dynamic e) {
          //   if (e is List) {
          //     return e.map((dynamic ee) => ee is int ? ee : null).toList();
          //   }

          //   return null;
          // }).toList();
          final histogram = <List<int>>[];
          for (final e in result) {
            if (e is List) {
              final eee = <int>[];
              for (final ee in e) {
                if (ee is int) {
                  eee.add(ee);
                }
              }
              histogram.add(eee);
            }
          }
          return histogram;
        }

        return [];
      });

  // Floor at 0 so unavailable/-1 estimates never become negative rates;
  // cap at 2000 sat/vB per CW-1597.
  static const int _maxFeeRate = 2000;

  static int _sanitizeFeeRate(double feeRate) {
    final rate = (stringDoubleToBitcoinAmount(feeRate.toString()) / 1000).round();
    if (rate < 0) {
      return 0;
    }
    if (rate > _maxFeeRate) {
      return _maxFeeRate;
    }
    return rate;
  }

  Future<List<int>> feeRates({BasedUtxoNetwork? network}) async {
    try {
      final topDouble = await estimatefee(p: 1);
      final middleDouble = await estimatefee(p: 5);
      final bottomDouble = await estimatefee(p: 10);
      final top = _sanitizeFeeRate(topDouble);
      final middle = _sanitizeFeeRate(middleDouble);
      final bottom = _sanitizeFeeRate(bottomDouble);

      return [bottom, middle, top];
    } catch (_) {
      return [];
    }
  }

  // https://electrumx.readthedocs.io/en/latest/protocol-methods.html#blockchain-headers-subscribe
  // example response:
  // {
  //   "height": 520481,
  //   "hex": "00000020890208a0ae3a3892aa047c5468725846577cfcd9b512b50000000000000000005dc2b02f2d297a9064ee103036c14d678f9afc7e3d9409cf53fd58b82e938e8ecbeca05a2d2103188ce804c4"
  // }

  Future<int?> getCurrentBlockChainTip() async {
    try {
      final result = await callWithTimeout(method: 'blockchain.headers.subscribe');
      if (result is Map<String, dynamic>) {
        return result["height"] as int;
      }
      return null;
    } on RequestFailedTimeoutException catch (_) {
      return null;
    } catch (e) {
      printV("getCurrentBlockChainTip: ${e.toString()}");
      return null;
    }
  }

  BehaviorSubject<Object>? chainTipSubscribe() {
    _id += 1;
    return subscribe<Object>(
        id: 'blockchain.headers.subscribe', method: 'blockchain.headers.subscribe');
  }

  // PIVX Sapling 0-conf mempool push feed: initial snapshot then the same
  // envelope on every change.
  BehaviorSubject<Object>? saplingMempoolSubscribe() {
    _id += 1;
    return subscribe<Object>(
        id: 'blockchain.sapling.mempool.subscribe',
        method: 'blockchain.sapling.mempool.subscribe');
  }

  BehaviorSubject<Object>? scripthashUpdate(String scripthash) {
    _id += 1;
    return subscribe<Object>(
        id: 'blockchain.scripthash.subscribe:$scripthash',
        method: 'blockchain.scripthash.subscribe',
        params: [scripthash]);
  }

  BehaviorSubject<T>? subscribe<T>(
      {required String id, required String method, List<Object> params = const []}) {
    try {
      if (socket == null) {
        return null;
      }
      final subscription = BehaviorSubject<T>();
      _regisrySubscription(id, subscription);
      socket!.write(jsonrpc(method: method, id: _id, params: params));

      return subscription;
    } catch (e) {
      printV("subscribe $e");
      return null;
    }
  }

  Future<dynamic> call(
      {required String method, List<Object> params = const [], Function(int)? idCallback}) async {
    if (!isConnected) return null;

    final completer = Completer<dynamic>();
    _id += 1;
    final id = _id;
    idCallback?.call(id);
    _registryTask(id, completer);
    _writeRegistered(id.toString(), jsonrpc(method: method, id: id, params: params));

    return completer.future;
  }

  Future<dynamic> callWithTimeout(
      {required String method, List<Object> params = const [], int timeout = 5000}) async {
    try {
      if (!isConnected) return null;

      final completer = Completer<dynamic>();
      _id += 1;
      final id = _id;
      _registryTask(id, completer);
      _writeRegistered(id.toString(), jsonrpc(method: method, id: id, params: params));
      Timer(Duration(milliseconds: timeout), () {
        if (!completer.isCompleted) {
          completer.completeError(RequestFailedTimeoutException(method, id));
        }
      });

      return completer.future;
    } catch (e) {
      printV("callWithTimeout $e");
      rethrow;
    }
  }

  Future<void> close() async {
    _connectAttempt++;
    _aliveTimer?.cancel();
    // Detached first, as in connect(): a close event landing before close()
    // returns would publish disconnected and schedule a reconnect.
    final closing = socket;
    socket = null;
    try {
      await closing?.close();
    } catch (_) {}
    onConnectionStatusChange = null;
    // Reset internal state when closing
    _resetInternalStateCompletely();
  }

  void _resetInternalState() {
    // Only clears errors and unterminated string, leaves tasks or reset ID
    // This preserves active subscriptions while clearing error state
    _errors.clear();
    unterminatedString = '';
  }

  void _resetInternalStateCompletely() {
    // call() has no deadline, so close() fails it or it hangs (node switch mid
    // shield sync). Batches keep their own timer, as on dev. Cost: a batch caller
    // waits up to 15s for its fallback.
    failPendingRequests(keepBatches: true);
    _id = 0;
    _tasks.clear();
    _batchSizes.clear();
    _errors.clear();
    unterminatedString = '';
  }

  // fail in-flight request completers on disconnect so callers awaiting call()
  // unblock instead of hanging. call() has no timeout, so a dropped/half-open
  // socket leaves the completer dangling forever (this wedged pivx shield sync
  // until restart). subscriptions are left alone so they resume on reconnect.
  @visibleForTesting
  void failPendingRequests({bool keepBatches = false}) {
    final pending = _tasks.entries
        .where((task) => !task.value.isSubscription && task.value.completer != null)
        .where((task) => !keepBatches || !task.key.startsWith('batch_'))
        .toList();
    for (final task in pending) {
      final completer = task.value.completer!;
      if (!completer.isCompleted) {
        completer.completeError(
            RequestFailedTimeoutException('connection_closed', 0));
      }
      _tasks.remove(task.key);
      _batchSizes.remove(task.key);
    }
  }

  // A write that throws hands the error to the caller; the registered task
  // would otherwise sit until failPendingRequests fails it with no listener.
  void _writeRegistered(String taskKey, String payload) {
    try {
      socket!.write(payload);
    } catch (_) {
      _tasks.remove(taskKey);
      _batchSizes.remove(taskKey);
      rethrow;
    }
  }

  void _registryTask(int id, Completer<dynamic> completer) =>
      _tasks[id.toString()] = SocketTask(completer: completer, isSubscription: false);

  void _regisrySubscription(String id, BehaviorSubject<dynamic> subject) =>
      _tasks[id] = SocketTask(subject: subject, isSubscription: true);

  void _finish(String id, Object? data) {
    if (_tasks[id] == null) {
      return;
    }

    if (!(_tasks[id]?.completer?.isCompleted ?? false)) {
      _tasks[id]?.completer!.complete(data);
    }

    if (!(_tasks[id]?.isSubscription ?? false)) {
      _tasks.remove(id);
    } else {
      _tasks[id]?.subject?.add(data);
    }
  }

  void _methodHandler({required String method, required Map<String, dynamic> request}) {
    switch (method) {
      case 'blockchain.headers.subscribe':
        final params = request['params'] as List<dynamic>;
        final id = 'blockchain.headers.subscribe';

        _tasks[id]?.subject?.add(params.last);
        break;
      case 'blockchain.scripthash.subscribe':
        final params = request['params'] as List<dynamic>;
        final scripthash = params.first as String?;
        final id = 'blockchain.scripthash.subscribe:$scripthash';

        _tasks[id]?.subject?.add(params.last);
        break;
      case 'blockchain.headers.subscribe':
        final params = request['params'] as List<dynamic>;
        _tasks[method]?.subject?.add(params.last);
        break;
      case 'blockchain.tweaks.subscribe':
        final params = request['params'] as List<dynamic>;
        _tasks[_tasks.keys.first]?.subject?.add(params.last);
        break;
      case 'blockchain.sapling.mempool.subscribe':
        final params = request['params'] as List<dynamic>;
        _tasks['blockchain.sapling.mempool.subscribe']?.subject?.add(params.last);
        break;
      default:
        break;
    }
  }

  int _statusChanges = 0;

  void _setConnectionStatus(ConnectionStatus status) {
    final change = ++_statusChanges;
    onConnectionStatusChange?.call(status);
    // A listener that reconnects swaps the socket inside the call above; a
    // teardown after it would destroy the new socket.
    if (change != _statusChanges) return;
    // A failed ping leaves an open socket in place, as on dev: a slow reply
    // must not be aborted. The wallet reconnects 5s later and connect() fails
    // the calls a half-open socket strands.
    if (!isConnected) {
      try {
        socket?.destroy();
      } catch (_) {}
      socket = null;
      failPendingRequests();
    }
  }

  void _handleResponse(dynamic response) {
    // Handle batch response
    if (response is List) {
      if (response.isEmpty) return;

      // Sort responses by ID to ensure correct order for batch processing
      response.sort((a, b) {
        try {
          final idA = int.parse(a['id'].toString().split('-').last);
          final idB = int.parse(b['id'].toString().split('-').last);
          return idA.compareTo(idB);
        } catch (_) {
          return 0;
        }
      });

      final firstItem = response.first as Map<String, dynamic>;
      final String firstIdAttr = firstItem['id'].toString();

      final String batchKey = firstIdAttr.contains('-')
          ? "batch_${firstIdAttr.split('-')[0].replaceAll('batch_', '')}"
          : firstIdAttr;

      // Extract the results from each item in the batch
      var results = response.map((item) {
        if (item is Map) {
          return item['result'] ?? item['error'];
        }
        return null;
      }).toList();

      // keepIndexes callers: compacting a reply with a missing item hands
      // later results to the wrong request, so place each by its id index and
      // leave holes null. Sized by the request: a hostile id cannot grow it.
      final size = _batchSizes.remove(batchKey);
      if (size != null) {
        results = List<dynamic>.filled(size, null);
        for (final item in response) {
          if (item is! Map) continue;
          final index = int.tryParse(item['id'].toString().split('-').last);
          if (index == null || index < 0 || index >= size) continue;
          results[index] = item['result'] ?? item['error'];
        }
      }

      _finish(batchKey, results);
      return;
    }

    // Handle single response
    if (response is Map<String, dynamic>) {
      final method = response['method'];
      final id = response['id'] as String?;
      final result = response['result'];

      try {
        final error = response['error'] as Map<String, dynamic>?;
        if (error != null) {
          final errorMessage = error['message'] as String?;
          if (errorMessage != null) {
            _errors[id!] = errorMessage;
          }
        }
      } catch (_) {}

      try {
        final error = response['error'] as String?;
        if (error != null) {
          _errors[id!] = error;
        }
      } catch (_) {}

      if (method is String) {
        _methodHandler(method: method, request: response);
        return;
      }

      if (id != null) {
        _finish(id, result);
      }
    }
  }

  String getErrorMessage(int id) => _errors[id.toString()] ?? '';

  bool get isInternalStateConsistent => _errors.isEmpty;
}

// FIXME: move me
bool isJSONStringCorrect(String source) {
  try {
    json.decode(source);
    return true;
  } catch (_) {
    return false;
  }
}

class RequestFailedTimeoutException implements Exception {
  RequestFailedTimeoutException(this.method, this.id);

  final String method;
  final int id;
}
