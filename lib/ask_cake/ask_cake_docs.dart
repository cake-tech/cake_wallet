import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;

class AskCakeDocsHit {
  const AskCakeDocsHit(this.excerpts, this.url);

  /// Passages to hand to the model.
  final String excerpts;

  /// The docs page the best passage came from; always shown to the user.
  final String url;
}

/// Keyword (BM25 + domain synonym expansion) search over the Cake Wallet docs
/// bundled in assets/ask_cake/docs_index.json. The model answers help questions
/// only from passages found here, so answers stay current with whatever docs
/// ship in the build. Rebuild the index with bench/ask_cake/docs/build_docs_index.py.
class AskCakeDocs {
  AskCakeDocs._(this._chunks, this._tf, this._idf, this._averageLength, this._titles, this._sections);

  final List<Set<String>> _titles;
  final List<Set<String>> _sections;

  static const _assetPath = 'assets/ask_cake/docs_index.json';
  static const _minScore = 6.0;
  static const _maxWords = 480;
  static const _stop = {
    'a', 'an', 'the', 'is', 'are', 'was', 'were', 'be', 'been', 'do', 'does', 'did', 'how', 'what', //
    'which', 'who', 'when', 'where', 'why', 'can', 'could', 'should', 'would', 'i', 'my', 'me', 'we', //
    'you', 'your', 'it', 'its', 'this', 'that', 'these', 'those', 'to', 'of', 'in', 'on', 'for', 'with', //
    'and', 'or', 'not', 'from', 'by', 'at', 'as', 'if', 'into', 'about', 'there', 'here', 'have', 'has', //
    'had', 'will', 'just', 'so', 'than', 'then', 'them', 'they', 'their', 'our', 'us', 'any', 'some', //
    'more', 'most', 'also', 'cake', 'wallet',
  };

  /// Query-only synonym / acronym expansions (weighted below exact query terms).
  static const _synonyms = <String, List<String>>{
    'btc': ['bitcoin'],
    'bitcoin': ['btc'],
    'xmr': ['monero'],
    'monero': ['xmr'],
    'ltc': ['litecoin'],
    'litecoin': ['ltc'],
    'eth': ['ethereum'],
    'ethereum': ['eth'],
    'zec': ['zcash'],
    'zcash': ['zec'],
    'sol': ['solana'],
    'solana': ['sol'],
    'bch': ['bitcoin', 'cash'],
    'doge': ['dogecoin'],
    'trx': ['tron'],
    'dcr': ['decred'],
    'ln': ['lightning'],
    '2fa': ['two', 'factor', 'totp'],
    'tx': ['transaction'],
    'seed': ['recovery', 'mnemonic', 'backup'],
    'mnemonic': ['seed', 'recovery'],
    'recovery': ['seed', 'mnemonic', 'restore'],
    'backup': ['seed', 'recovery'],
    'bitbox': ['hardware', 'bitbox02'],
    'bitbox02': ['hardware', 'bitbox'],
    'ledger': ['hardware'],
    'trezor': ['hardware'],
    'coldcard': ['hardware'],
    'keystone': ['hardware'],
    'iphone': ['ios'],
    'ipad': ['ios'],
    'mac': ['macos'],
    'email': ['support', 'contact'],
    'contact': ['support'],
    'helpdesk': ['support'],
    'agent': ['support', 'chat'],
    'human': ['support', 'chat'],
  };

  /// Multi-word query phrase expansions.
  static final _phraseSynonyms = <(RegExp, List<String>)>[
    (RegExp(r'\b(customer service|help desk|reach you|contact you|talk to someone|email cake)\b'), ['support', 'contact', 'email']),
    (RegExp(r'\b(recovery phrase|seed phrase|backup words|12 words|24 words|25 words)\b'), ['seed', 'mnemonic', 'backup']),
    (RegExp(r'\b(restore|import|recover)\b.{0,25}\bwallet\b'), ['restore', 'existing', 'seed']),
    (RegExp(r'\blightning\s+(address|username|balance|deposit|withdraw|invoice)\b'), ['bitcoin', 'lightning']),
  ];

  final List<Map<String, dynamic>> _chunks;
  final List<(Map<String, int>, int)> _tf;
  final Map<String, double> _idf;
  final double _averageLength;

  static Future<AskCakeDocs>? _instance;

  static Future<AskCakeDocs> load() => _instance ??= _load();

  factory AskCakeDocs.fromJsonString(String raw) => _parse(raw);

  static Future<AskCakeDocs> _load() async => _parse(await rootBundle.loadString(_assetPath));

  static AskCakeDocs _parse(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final chunks = (decoded['chunks'] as List).cast<Map<String, dynamic>>();
    final tf = <(Map<String, int>, int)>[];
    final df = <String, int>{};
    final titles = <Set<String>>[];
    final sections = <Set<String>>[];
    for (final chunk in chunks) {
      final titleTokens = _tokens(chunk['t'] as String);
      final sectionTokens = _tokens(chunk['s'] as String);
      titles.add(titleTokens.toSet());
      sections.add(sectionTokens.toSet());
      // Title and section words count three times.
      final heading = [...titleTokens, ...sectionTokens];
      final words = [..._tokens(chunk['x'] as String), ...heading, ...heading, ...heading];
      final counts = <String, int>{};
      for (final word in words) {
        counts[word] = (counts[word] ?? 0) + 1;
      }
      tf.add((counts, words.length));
      for (final word in counts.keys) {
        df[word] = (df[word] ?? 0) + 1;
      }
    }
    final n = chunks.length;
    final idf = df.map((word, d) => MapEntry(word, log(1 + (n - d + 0.5) / (d + 0.5))));
    final average = tf.fold<int>(0, (sum, entry) => sum + entry.$2) / max(1, n);
    return AskCakeDocs._(chunks, tf, idf, average, titles, sections);
  }

  /// "back up" and "backup", "e-mail" and "email" are the same word to a reader.
  static String _normalise(String text) => text
      .toLowerCase()
      .replaceAllMapped(RegExp(r'\bback(ed|ing|s)? up\b'), (_) => 'backup')
      .replaceAll(RegExp(r'\be-mail\b'), 'email')
      .replaceAll(RegExp(r'\bbitbox\s*02\b'), 'bitbox02');

  static List<String> _tokens(String text) => RegExp(r'[a-z0-9]+')
      .allMatches(_normalise(text))
      .map((m) => m.group(0)!)
      .where((w) => w.length > 1 && !_stop.contains(w))
      .map(_stem)
      .toList();

  static String _stem(String word) {
    // Keep short words & -ss/-us roots intact ("address" == "addresses", "status" == "statuses").
    if (word.endsWith('sses') && word.length > 5) return word.substring(0, word.length - 2);
    if (word.endsWith('uses') && word.length > 5) return word.substring(0, word.length - 2);
    if (word.endsWith('ss') || word.endsWith('us')) return word;
    if (word.length > 5 && word.endsWith('ies')) return '${word.substring(0, word.length - 3)}y';
    if (word.length > 5 && word.endsWith('ing')) {
      final base = word.substring(0, word.length - 3);
      return base;
    }
    if (word.length > 4 && word.endsWith('ed')) {
      return word.substring(0, word.length - 2);
    }
    if (word.length > 4 && word.endsWith('es')) {
      // "addresses" handled above; "restores" -> "restor", "fees" handled below
      return word.substring(0, word.length - 2);
    }
    if (word.length >= 4 && word.endsWith('s') && !word.endsWith('is') && !word.endsWith('os')) {
      return word.substring(0, word.length - 1);
    }
    // Trim trailing silent 'e' on 6+ char verbs so "restore"/"restoring"/"restored" all become "restor"
    if (word.length >= 6 && word.endsWith('e') && !word.endsWith('ee')) {
      return word.substring(0, word.length - 1);
    }
    return word;
  }

  /// Best passages for [query], or null when the docs have nothing relevant.
  /// When [leadWithIntro] is true (default), the page introduction precedes a
  /// matching sub-section so overview facts (coin lists, block times) stay visible.
  AskCakeDocsHit? search(String query, {int count = 3, bool leadWithIntro = true}) {
    const k1 = 1.4;
    const b = 0.6;
    final normQuery = _normalise(query);
    final rawTerms = RegExp(r'[a-z0-9]+')
        .allMatches(normQuery)
        .map((m) => m.group(0)!)
        .where((w) => w.length > 1 && !_stop.contains(w))
        .toList();
    final terms = rawTerms.map(_stem).toList();
    final distinct = terms.toSet();

    // Build weighted synonym terms (lower weight so exact query words dominate).
    final synWeights = <String, double>{};
    for (final raw in rawTerms) {
      final list = _synonyms[raw] ?? _synonyms[_stem(raw)];
      if (list != null) {
        for (final s in list) {
          final st = _stem(s);
          if (!distinct.contains(st)) synWeights[st] = max(synWeights[st] ?? 0, 0.55);
        }
      }
    }
    for (final (re, words) in _phraseSynonyms) {
      if (re.hasMatch(normQuery)) {
        for (final w in words) {
          final st = _stem(w);
          if (!distinct.contains(st)) synWeights[st] = max(synWeights[st] ?? 0, 0.75);
        }
      }
    }
    final expandedDistinct = {...distinct, ...synWeights.keys};

    final scored = <(double, int)>[];
    for (var i = 0; i < _chunks.length; i++) {
      final (counts, length) = _tf[i];
      var score = 0.0;
      for (final term in terms) {
        final f = counts[term];
        if (f == null) continue;
        score += (_idf[term] ?? 0) * f * (k1 + 1) / (f + k1 * (1 - b + b * length / _averageLength));
      }
      for (final entry in synWeights.entries) {
        final f = counts[entry.key];
        if (f == null) continue;
        score += entry.value * (_idf[entry.key] ?? 0) * f * (k1 + 1) / (f + k1 * (1 - b + b * length / _averageLength));
      }
      if (score <= 0) continue;
      // Passages that cover more of the question's words beat ones that repeat a single word.
      final exactCov = distinct.where(counts.containsKey).length;
      final synCov = synWeights.keys.where(counts.containsKey).length;
      final covDenom = max(1, distinct.length);
      score *= 0.5 + min(1.0, (exactCov + 0.5 * synCov) / covDenom);
      // A page whose whole title is in the question ("Support", "Hardware wallet") is the page asked about.
      final title = _titles[i];
      if (title.isNotEmpty && expandedDistinct.containsAll(title)) {
        score = score * (distinct.containsAll(title) ? 1.5 : 1.35) + (distinct.containsAll(title) ? 3.0 : 2.2);
      }
      // A section whose heading is the question itself (FAQ entries) answers it directly.
      final section = _sections[i];
      if (section.isNotEmpty && section.containsAll(distinct) && section.length <= distinct.length + 2) {
        score = score * 1.3 + 2;
      }
      scored.add((score, i));
    }
    if (scored.isEmpty) return null;
    scored.sort((x, y) => y.$1.compareTo(x.$1));
    if (scored.first.$1 < _minScore) return null;

    final picked = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final (_, index) in scored) {
      final chunk = _chunks[index];
      if (!seen.add('${chunk['u']}#${chunk['s']}')) continue;
      picked.add(chunk);
      if (picked.length == count) break;
    }
    final top = picked.first;
    final intro = _chunks.where((c) => c['u'] == top['u'] && c['s'] == '').firstOrNull;
    final ordered = leadWithIntro
        ? [if (intro != null && !identical(intro, top)) intro, ...picked]
        : [top, if (intro != null && !identical(intro, top)) intro, ...picked.skip(1)];

    final parts = <String>[];
    final used = <String>{};
    var words = 0;
    for (final chunk in ordered) {
      if (!used.add('${chunk['u']}#${chunk['s']}')) continue;
      final text = (chunk['x'] as String).split(RegExp(r'\s+')).take(170).join(' ');
      words += text.split(' ').length;
      if (words > _maxWords && parts.isNotEmpty) break;
      final section = chunk['s'] as String;
      parts.add('[${chunk['t']}${section.isEmpty ? '' : ' / $section'}] $text');
    }
    return AskCakeDocsHit(parts.join('\n\n'), top['u'] as String);
  }
}
