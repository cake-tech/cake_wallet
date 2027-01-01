import "dart:async";
import "dart:io";
import "dart:isolate";
import "dart:math";
import "dart:typed_data";

import "package:cw_core/exceptions/cake_exception.dart";

/// Thrown by [NanoPow.compute] when its search was cancelled, and for block-building work still
/// queued when the wallet stops.
class NanoPowCancelled extends CakeException {
  const NanoPowCancelled() : super("Nano proof of work cancelled");
}

/// Nano proof of work computed on this device, for when no work server answers.
///
/// A block's work is an 8-byte nonce such that BLAKE2b-64(nonce (little-endian) || root), read as
/// a little-endian unsigned 64-bit number, is at least the block type's threshold. The `work`
/// field of a block is that nonce in big-endian hex.
class NanoPow {
  /// Send and change blocks.
  static const String sendThreshold = "fffffff800000000";

  /// Receive and open blocks.
  static const String receiveThreshold = "fffffe0000000000";

  /// Finds a nonce for [rootHex] (the previous block's hash, or the public key for an open
  /// block) whose work value reaches [thresholdHex], using one isolate per processor.
  /// When [cancel] completes first, the search stops and [NanoPowCancelled] is thrown.
  static Future<String> compute(String rootHex, String thresholdHex,
      {int? workers, Future<void>? cancel}) async {
    final root = _rootWords(rootHex);
    final threshold = _parseU64(thresholdHex);
    final count = max(1, workers ?? Platform.numberOfProcessors);
    final results = ReceivePort();
    final isolates = <Isolate>[];
    final start = Random.secure();
    try {
      for (var i = 0; i < count; i++) {
        // Each worker starts at its own random 64-bit point; overlapping ranges are harmless.
        final seed = (start.nextInt(1 << 32) << 32) | start.nextInt(1 << 32);
        final args = <Object>[results.sendPort, root, threshold, seed];
        isolates.add(await Isolate.spawn(_search, args, errorsAreFatal: true));
      }
      final found = results.first.then<int?>((nonce) => nonce as int);
      final nonce = cancel == null
          ? await found
          : await Future.any<int?>([found, cancel.then<int?>((_) => null)]);
      if (nonce == null) {
        throw const NanoPowCancelled();
      }
      return _u64ToHex(nonce);
    } finally {
      for (final isolate in isolates) {
        isolate.kill(priority: Isolate.immediate);
      }
      results.close();
    }
  }

  /// The work value of [workHex] for [rootHex], as 16 hex digits.
  static String value(String rootHex, String workHex) =>
      _u64ToHex(_Hasher(_rootWords(rootHex)).hash(_parseU64(workHex)));

  /// Whether [workHex] reaches [thresholdHex] for [rootHex].
  static bool isValid(String rootHex, String workHex, String thresholdHex) =>
      _atLeast(_Hasher(_rootWords(rootHex)).hash(_parseU64(workHex)), _parseU64(thresholdHex));

  static void _search(List<Object> args) {
    final port = args[0] as SendPort;
    final hasher = _Hasher(args[1] as List<int>);
    final threshold = args[2] as int;
    var nonce = args[3] as int;
    while (!_atLeast(hasher.hash(nonce), threshold)) {
      nonce += 1; // wraps at 2^64
    }
    port.send(nonce);
  }

  /// Unsigned 64-bit comparison of two Dart ints holding u64 bit patterns.
  static bool _atLeast(int a, int b) => (a ^ _signBit) >= (b ^ _signBit);

  static const int _signBit = -0x8000000000000000;

  static List<int> _rootWords(String rootHex) {
    final hex = rootHex.trim();
    if (!RegExp(r"^[0-9a-fA-F]{64}$").hasMatch(hex)) {
      throw ArgumentError("A work root is 32 bytes of hex");
    }
    // BLAKE2b reads its message as little-endian 64-bit words.
    final words = <int>[];
    for (var w = 0; w < 4; w++) {
      var word = 0;
      for (var b = 7; b >= 0; b--) {
        final at = (w * 8 + b) * 2;
        word = (word << 8) | int.parse(hex.substring(at, at + 2), radix: 16);
      }
      words.add(word);
    }
    return words;
  }

  static int _parseU64(String hex) {
    final h = hex.trim();
    if (!RegExp(r"^[0-9a-fA-F]{16}$").hasMatch(h)) {
      throw ArgumentError("A work value is 8 bytes of hex");
    }
    return (int.parse(h.substring(0, 8), radix: 16) << 32) | int.parse(h.substring(8), radix: 16);
  }

  static String _u64ToHex(int v) {
    final high = (v >> 32) & 0xffffffff;
    final low = v & 0xffffffff;
    return high.toRadixString(16).padLeft(8, "0") + low.toRadixString(16).padLeft(8, "0");
  }
}

/// BLAKE2b with an 8-byte digest of the 40-byte message nonce || root, as one final block.
/// Buffers are allocated once per search, not once per nonce.
class _Hasher {
  _Hasher(List<int> root) {
    _m[1] = root[0];
    _m[2] = root[1];
    _m[3] = root[2];
    _m[4] = root[3];
  }

  final Int64List _m = Int64List(16);
  final Int64List _v = Int64List(16);

  static const int _iv0 = 0x6a09e667f3bcc908;
  static const int _iv1 = -0x4498517a7b3558c5; // 0xbb67ae8584caa73b
  static const int _iv2 = 0x3c6ef372fe94f82b;
  static const int _iv3 = -0x5ab00ac5a0e2c90f; // 0xa54ff53a5f1d36f1
  static const int _iv4 = 0x510e527fade682d1;
  static const int _iv5 = -0x64fa9773d4c193e1; // 0x9b05688c2b3e6c1f
  static const int _iv6 = 0x1f83d9abfb41bd6b;
  static const int _iv7 = 0x5be0cd19137e2179;

  // Parameter block: digest length 8, no key, fanout 1, depth 1.
  static const int _h0 = _iv0 ^ 0x01010008;

  // The message schedule of the 12 rounds, flattened (rounds 10 and 11 repeat 0 and 1).
  static final Int32List _sigma = Int32List.fromList(const [
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    14,
    10,
    4,
    8,
    9,
    15,
    13,
    6,
    1,
    12,
    0,
    2,
    11,
    7,
    5,
    3,
    11,
    8,
    12,
    0,
    5,
    2,
    15,
    13,
    10,
    14,
    3,
    6,
    7,
    1,
    9,
    4,
    7,
    9,
    3,
    1,
    13,
    12,
    11,
    14,
    2,
    6,
    5,
    10,
    4,
    0,
    15,
    8,
    9,
    0,
    5,
    7,
    2,
    4,
    10,
    15,
    14,
    1,
    11,
    12,
    6,
    8,
    3,
    13,
    2,
    12,
    6,
    10,
    0,
    11,
    8,
    3,
    4,
    13,
    7,
    5,
    15,
    14,
    1,
    9,
    12,
    5,
    1,
    15,
    14,
    13,
    4,
    10,
    0,
    7,
    6,
    3,
    9,
    2,
    8,
    11,
    13,
    11,
    7,
    14,
    12,
    1,
    3,
    9,
    5,
    0,
    15,
    4,
    8,
    6,
    2,
    10,
    6,
    15,
    14,
    9,
    11,
    3,
    0,
    8,
    12,
    2,
    13,
    7,
    1,
    4,
    10,
    5,
    10,
    2,
    8,
    4,
    7,
    6,
    1,
    5,
    15,
    11,
    9,
    14,
    3,
    12,
    13,
    0,
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    14,
    10,
    4,
    8,
    9,
    15,
    13,
    6,
    1,
    12,
    0,
    2,
    11,
    7,
    5,
    3,
  ]);

  /// The work value (little-endian u64 of the digest) of [nonce].
  int hash(int nonce) {
    final m = _m;
    final v = _v;
    final sigma = _sigma;
    m[0] = nonce;
    v[0] = _h0;
    v[1] = _iv1;
    v[2] = _iv2;
    v[3] = _iv3;
    v[4] = _iv4;
    v[5] = _iv5;
    v[6] = _iv6;
    v[7] = _iv7;
    v[8] = _iv0;
    v[9] = _iv1;
    v[10] = _iv2;
    v[11] = _iv3;
    v[12] = _iv4 ^ 40; // bytes hashed
    v[13] = _iv5;
    v[14] = ~_iv6; // last block
    v[15] = _iv7;
    for (var s = 0; s < 192; s += 16) {
      _g(v, 0, 4, 8, 12, m[sigma[s]], m[sigma[s + 1]]);
      _g(v, 1, 5, 9, 13, m[sigma[s + 2]], m[sigma[s + 3]]);
      _g(v, 2, 6, 10, 14, m[sigma[s + 4]], m[sigma[s + 5]]);
      _g(v, 3, 7, 11, 15, m[sigma[s + 6]], m[sigma[s + 7]]);
      _g(v, 0, 5, 10, 15, m[sigma[s + 8]], m[sigma[s + 9]]);
      _g(v, 1, 6, 11, 12, m[sigma[s + 10]], m[sigma[s + 11]]);
      _g(v, 2, 7, 8, 13, m[sigma[s + 12]], m[sigma[s + 13]]);
      _g(v, 3, 4, 9, 14, m[sigma[s + 14]], m[sigma[s + 15]]);
    }
    // The digest is the first 8 bytes of h0 ^ v0 ^ v8, read little-endian.
    return _h0 ^ v[0] ^ v[8];
  }

  @pragma("vm:prefer-inline")
  static void _g(Int64List v, int a, int b, int c, int d, int x, int y) {
    var va = v[a] + v[b] + x;
    var vd = v[d] ^ va;
    vd = (vd >>> 32) | (vd << 32);
    var vc = v[c] + vd;
    var vb = v[b] ^ vc;
    vb = (vb >>> 24) | (vb << 40);
    va = va + vb + y;
    vd = vd ^ va;
    vd = (vd >>> 16) | (vd << 48);
    vc = vc + vd;
    vb = vb ^ vc;
    vb = (vb >>> 63) | (vb << 1);
    v[a] = va;
    v[b] = vb;
    v[c] = vc;
    v[d] = vd;
  }
}
