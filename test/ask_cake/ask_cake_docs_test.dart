import 'dart:convert';
import 'dart:io';

import 'package:cake_wallet/ask_cake/ask_cake_docs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final docs = AskCakeDocs.fromJsonString(File('assets/ask_cake/docs_index.json').readAsStringSync());
  final selftest =
      (jsonDecode(File('assets/ask_cake/selftest_cases.json').readAsStringSync()) as Map<String, dynamic>)['cases_help']
          as List;

  test('docs retrieval benchmark across all cases_help queries', () {
    var urlHits = 0;
    var urlTotal = 0;
    var answerHits = 0;
    final misses = <String>[];

    for (final raw in selftest.cast<Map<String, dynamic>>()) {
      final urls = (raw['url'] as List?)?.cast<String>() ?? const [];
      if (urls.isEmpty) continue;
      urlTotal++;
      final q = (raw['turns'] as List).last as String;
      final hit = docs.search(q);
      final urlOk = hit != null && urls.any((u) => hit.url.toLowerCase().contains(u.toLowerCase()));
      final say = (raw['say'] as List?) ?? const [];
      final combined = hit == null ? '' : '${hit.excerpts}\n${hit.url}'.toLowerCase();
      final ansOk = hit != null &&
          say.every((group) => (group as List).cast<String>().any((opt) => combined.contains(opt.toLowerCase())));
      if (urlOk) urlHits++;
      if (urlOk && ansOk) answerHits++;
      if (!urlOk || !ansOk) {
        misses.add('${raw['id']}: "$q" -> url=${hit?.url ?? "NONE"} (want $urls, urlOk=$urlOk, ansOk=$ansOk)');
      }
    }

    // ignore: avoid_print
    print('[DOCS BENCH] cases_help: url=$urlHits/$urlTotal, url+answer=$answerHits/$urlTotal');
    for (final m in misses) {
      // ignore: avoid_print
      print('  MISS $m');
    }
    expect(urlHits, greaterThanOrEqualTo(18));
  });

  test('support contact, email, and synonym retrieval audit', () {
    final probes = <String, ({String urlPart, String mustContain})>{
      'what is cake wallet support email': (urlPart: '/support/support', mustContain: 'support@cakewallet.com'),
      'how can I email Cake Wallet': (urlPart: '/support/support', mustContain: 'support@cakewallet.com'),
      'how do I reach customer service': (urlPart: '/support/support', mustContain: 'support@cakewallet.com'),
      'how do I contact ChangeNOW support': (urlPart: '/support/swap', mustContain: '@'),
      'how do I restore my XMR wallet': (urlPart: 'restore', mustContain: 'restore'),
      'how do I back up my BTC recovery phrase': (urlPart: 'backup', mustContain: 'seed'),
    };
    var passed = 0;
    for (final entry in probes.entries) {
      final hit = docs.search(entry.key);
      final ok = hit != null &&
          hit.url.toLowerCase().contains(entry.value.urlPart) &&
          hit.excerpts.toLowerCase().contains(entry.value.mustContain.toLowerCase());
      if (ok) passed++;
      // ignore: avoid_print
      print('  PROBE [${ok ? "PASS" : "FAIL"}] "${entry.key}" -> ${hit?.url ?? "NONE"}');
    }
    // ignore: avoid_print
    print('[DOCS PROBES] $passed/${probes.length} passed');
  });
}
