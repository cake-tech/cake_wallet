import "dart:math";

import "package:blockchain_utils/blockchain_utils.dart";

/// Txids taken from the bytes a node sent, for transactions we didn't build ourselves.
class RawTransactionId {
  static const int _witnessFlag = 0x01;
  static const int _mwebFlag = 0x08;

  /// Whether [hex] really is the transaction [txId].
  static bool matches(String? hex, String txId) => hex != null && fromHex(hex) == txId;

  /// The txid of [hex], or null when it isn't a well-formed transaction.
  // BtcTransaction.txId() hashes a re-encoding, which can differ for unusual scripts.
  static String? fromHex(String hex) {
    try {
      final raw = BytesUtils.fromHexString(hex);
      final flag = raw[4] == 0 ? raw[5] : 0;
      final bodyStart = flag == 0 ? 4 : 6;
      var cursor = bodyStart;

      int readVarint() {
        final (:value, :size) = _varintAt(raw, cursor);
        cursor += size;
        return value;
      }

      final inputCount = readVarint();
      for (var i = 0; i < inputCount; i++) {
        cursor += 36;
        final scriptLength = readVarint();
        cursor += scriptLength + 4;
      }

      final outputCount = readVarint();
      for (var i = 0; i < outputCount; i++) {
        cursor += 8;
        final scriptLength = readVarint();
        cursor += scriptLength;
      }
      final bodyEnd = cursor;

      if (flag & _witnessFlag != 0) {
        for (var i = 0; i < inputCount; i++) {
          final itemCount = readVarint();
          for (var j = 0; j < itemCount; j++) {
            final length = readVarint();
            cursor += length;
          }
        }
      }

      final lockTimeStart = raw.length - 4;
      final hasMweb = flag & _mwebFlag != 0;
      if (hasMweb ? cursor > lockTimeStart : cursor != lockTimeStart) {
        return null;
      }

      final hash = QuickCrypto.sha256DoubleHash([
        ...raw.sublist(0, 4),
        ...raw.sublist(bodyStart, bodyEnd),
        ...raw.sublist(lockTimeStart),
      ]);
      return BytesUtils.toHexString(hash.reversed.toList());
    } catch (_) {
      return null;
    }
  }

  static ({int value, int size}) _varintAt(List<int> raw, int offset) {
    final decoded = IntUtils.decodeVarint(raw.sublist(offset, min(offset + 9, raw.length)));
    return (value: decoded.item1, size: decoded.item2);
  }
}
