import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cake_wallet/ask_cake/ask_cake_docs.dart';
import 'package:cake_wallet/ask_cake/ask_cake_guards.dart';
import 'package:cake_wallet/ask_cake/ask_cake_model.dart';
import 'package:cake_wallet/ask_cake/ask_cake_router.dart';
import 'package:cake_wallet/ask_cake/selftest/ask_cake_selftest.dart';
import 'package:flutter_test/flutter_test.dart';

/// Persistent JSON-lines client for `bench/ask_cake/harness/ask_cake_native_host`.
class _NativeHostClient {
  _NativeHostClient._(this._proc, this._lines);

  final Process _proc;
  final StreamIterator<String> _lines;

  static Future<_NativeHostClient> start(String binaryPath) async {
    final proc = await Process.start(binaryPath, const []);
    final lines = StreamIterator<String>(proc.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    return _NativeHostClient._(proc, lines);
  }

  Future<dynamic> call(Map<String, dynamic> req) async {
    _proc.stdin.writeln(jsonEncode(req));
    await _proc.stdin.flush();
    if (!await _lines.moveNext()) {
      final err = await _proc.stderr.transform(utf8.decoder).join();
      throw StateError('native_host exited unexpectedly: $err');
    }
    final resp = jsonDecode(_lines.current) as Map<String, dynamic>;
    if (resp['ok'] != true) {
      throw AskCakeModelException(resp['code'] as String? ?? 'error', resp['message'] as String?);
    }
    return resp['result'];
  }

  Future<void> close() async {
    try {
      _proc.stdin.writeln('{"cmd":"quit"}');
      await _proc.stdin.flush();
    } catch (_) {}
    await _lines.cancel();
    _proc.kill();
  }
}

/// Real Dart tokenizer + prompt builder + confidence calculation backed by Core ML
/// via `ask_cake_native_host` (compiled directly with ios/Runner/AskCakeModel.swift).
class _ProcessAskCakeRouter implements AskCakeRouter {
  _ProcessAskCakeRouter(this._host, this._tokenizer, {this.units = 'all'});

  final _NativeHostClient _host;
  final AskCakeRouterTokenizer _tokenizer;
  final String units;

  int calls = 0;
  double totalMs = 0;
  Map<String, dynamic>? loadInfo;

  @override
  Future<String?> prepare({String? path}) async {
    final res = await _host.call({'cmd': 'routerLoad', 'path': path, 'units': units, 'mode': 'direct'});
    loadInfo = (res as Map).cast<String, dynamic>();
    return loadInfo?['loaded'] == true ? null : (loadInfo?['reason'] as String? ?? 'loadFailed');
  }

  @override
  Future<AskCakeLabel> route({
    required String coin,
    required List<String> earlier,
    required String message,
    String? pendingTool,
  }) async {
    final ids = CoreMlAskCakeRouter.encodeWithinBudget(
      _tokenizer,
      coin: coin,
      earlier: earlier,
      message: message,
      pendingTool: pendingTool,
    );
    final res = (await _host.call({
      'cmd': 'routerGenerate',
      'ids': ids,
      'stops': [_tokenizer.endOfTurn, _tokenizer.endOfText],
      'maxNew': 80,
    }) as Map)
        .cast<String, dynamic>();
    final generated = (res['ids'] as List? ?? const []).cast<int>();
    final probs = (res['conf'] as List? ?? const []).cast<num>();
    final ms = (res['ms'] as num?)?.toDouble() ?? 0.0;
    calls++;
    totalMs += ms;
    final label = CoreMlAskCakeRouter.parse(_tokenizer.decode(generated));
    final conf = CoreMlAskCakeRouter.toolConfidence(_tokenizer, generated, probs);
    if (conf != null) label['_conf'] = conf;
    return label;
  }

  @override
  Future<void> release() async {
    await _host.call({'cmd': 'routerUnload'});
  }
}

/// Real Apple Foundation Models on macOS 26+/27+ via `ask_cake_native_host`.
class _ProcessAfmModel implements AskCakeLanguageModel {
  _ProcessAfmModel(this._host);

  final _NativeHostClient _host;

  @override
  Future<AskCakeAvailability> availability() async {
    final info = (await _host.call({'cmd': 'availability'}) as Map).cast<String, dynamic>();
    return AskCakeAvailability(
      available: info['available'] == true,
      modelName: info['model'] as String?,
      reason: info['reason'] as String?,
      contextSize: info['contextSize'] as int?,
    );
  }

  @override
  Future<String> createSession(String instructions, {bool permissive = false}) async =>
      (await _host.call({'cmd': 'createSession', 'instructions': instructions, 'permissive': permissive})) as String;

  @override
  Future<void> disposeSession(String sessionId) async {
    await _host.call({'cmd': 'disposeSession', 'sessionId': sessionId});
  }

  @override
  Future<String> respond(String sessionId, String prompt) async =>
      (await _host.call({'cmd': 'respond', 'sessionId': sessionId, 'prompt': prompt})) as String;

  @override
  Future<Map<String, dynamic>> respondStructured(
      String sessionId, String prompt, String schemaName, List<AskCakeField> fields) async {
    final raw = (await _host.call({
      'cmd': 'respond',
      'sessionId': sessionId,
      'prompt': prompt,
      'schema': {'name': schemaName, 'properties': fields.map((f) => f.toMap()).toList()},
    })) as String;
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  }
}

/// Fast deterministic stub model for 0ms phrasing / extractive docs testing.
class _DeterministicStubModel implements AskCakeLanguageModel {
  int _nextId = 0;

  @override
  Future<AskCakeAvailability> availability() async =>
      const AskCakeAvailability(available: true, modelName: 'DeterministicStub', contextSize: 8192);

  @override
  Future<String> createSession(String instructions, {bool permissive = false}) async => 'stub-${_nextId++}';

  @override
  Future<void> disposeSession(String sessionId) async {}

  @override
  Future<String> respond(String sessionId, String prompt) async {
    if (prompt.startsWith('DATA:\n')) return '';
    if (prompt.startsWith('DOCS:\n')) {
      final cut = prompt.indexOf('\n\nQuestion:');
      return cut > 6 ? prompt.substring(6, cut).trim() : prompt;
    }
    return 'I can help with your Cake Wallet balances, transactions, swaps, contacts, settings, and documentation.';
  }

  @override
  Future<Map<String, dynamic>> respondStructured(
      String sessionId, String prompt, String schemaName, List<AskCakeField> fields) async =>
      const {};
}

void main() {
  final modelPath = Platform.environment['ASK_CAKE_E2E_MODEL'];
  final useAfm = Platform.environment['ASK_CAKE_E2E_AFM'] == '1';
  final units = Platform.environment['ASK_CAKE_E2E_UNITS'] ?? 'all';
  final outPath = Platform.environment['ASK_CAKE_E2E_OUT'];
  final tokPath = Platform.environment['ASK_CAKE_E2E_TOKENIZER'] ?? 'assets/ask_cake/router_tokenizer.json';
  final hostPath = Platform.environment['ASK_CAKE_NATIVE_HOST'] ?? 'bench/ask_cake/harness/ask_cake_native_host';

  test(
    'Headless Dart + Core ML E2E across all 185 selftest cases',
    () async {
      final host = await _NativeHostClient.start(hostPath);
      try {
        final tokenizer = AskCakeRouterTokenizer.fromJson(File(tokPath).readAsStringSync());
        final router = _ProcessAskCakeRouter(host, tokenizer, units: units);
        final err = await router.prepare(path: modelPath);
        expect(err, isNull, reason: 'Failed to load Core ML router: $err');

        final guards = AskCakeGuards(
            (jsonDecode(File('assets/ask_cake/seed_words.json').readAsStringSync()) as List).cast<String>().toSet());
        final docs = AskCakeDocs.fromJsonString(File('assets/ask_cake/docs_index.json').readAsStringSync());
        final model = useAfm ? _ProcessAfmModel(host) : _DeterministicStubModel();

        final selfTest = AskCakeSelfTest(model)
          ..router = router
          ..guards = guards
          ..docs = docs;
        final sets = AskCakeSelfTest.parseCases(File('assets/ask_cake/selftest_cases.json').readAsStringSync());

        final summaries = <String, dynamic>{};
        var totalPass = 0;
        var totalCases = 0;
        final allFails = <Map<String, dynamic>>[];

        for (final entry in sets.entries) {
          final results = <SelfTestCaseResult>[];
          for (final testCase in entry.value) {
            results.add(await selfTest.runCase(entry.key, testCase));
          }
          final summary = SelfTestSetSummary(entry.key, results);
          totalPass += summary.passed;
          totalCases += summary.total;
          final setFails = [
            for (final r in results)
              if (!r.passed)
                {
                  'set': r.set,
                  'id': r.id,
                  'cat': r.category,
                  'route': r.lastRoute,
                  'fails': r.fails,
                }
          ];
          allFails.addAll(setFails);
          summaries[entry.key] = {
            'passed': summary.passed,
            'total': summary.total,
            'mean_ms': (summary.meanSeconds * 1000).round(),
            'median_ms': (summary.medianSeconds * 1000).round(),
            'p100_ms': (summary.slowestSeconds * 1000).round(),
            'errors': summary.modelErrors,
            'by_category': summary.byCategory,
            'fails': setFails,
          };
          // ignore: avoid_print
          print(
              '[E2E ${useAfm ? "AFM" : "STUB"}] ${entry.key.padRight(14)}: ${summary.passed}/${summary.total} '
              '(med ${(summary.medianSeconds * 1000).round()} ms, err ${summary.modelErrors})');
        }

        final avgRouterMs = router.calls == 0 ? 0.0 : router.totalMs / router.calls;
        // ignore: avoid_print
        print('[E2E TOTAL] $totalPass/$totalCases passed | router avg ${avgRouterMs.toStringAsFixed(1)} ms (${router.calls} calls)');
        for (final f in allFails) {
          // ignore: avoid_print
          print('  FAIL ${f['set']}:${f['id']} [${f['route']}] -> ${f['fails']}');
        }

        if (outPath != null && outPath.isNotEmpty) {
          final outFile = File(outPath);
          outFile.parent.createSync(recursive: true);
          outFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
            'model': modelPath,
            'afm': useAfm,
            'units': units,
            'load_info': router.loadInfo,
            'total_passed': totalPass,
            'total_cases': totalCases,
            'router_calls': router.calls,
            'router_avg_ms': double.parse(avgRouterMs.toStringAsFixed(2)),
            'sets': summaries,
          }));
        }
        // Fail only on hard crashes/unrecoverable errors; numeric score is tracked as a metric.
        expect(totalCases, greaterThan(0));
      } finally {
        await host.close();
      }
    },
    skip: modelPath == null || modelPath.isEmpty
        ? 'Set ASK_CAKE_E2E_MODEL=<path.mlpackage> to run live Core ML E2E suite'
        : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
