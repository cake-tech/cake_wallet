import 'dart:math' show min;

import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/exceptions/cake_exception.dart';

/// Normalizes a raw transaction hex string: trims whitespace, lowercases and
/// strips an optional `0x` prefix. Throws [ScanValueException] when the result
/// is empty, has odd length or contains non-hex characters, so malformed
/// input is rejected before any broadcast attempt.
String normalizeRawTxHex(String input) {
  var hex = input.trim().toLowerCase();
  if (hex.startsWith('0x')) hex = hex.substring(2);
  if (hex.isEmpty || hex.length.isOdd || !RegExp(r'^[0-9a-f]+$').hasMatch(hex)) {
    throw const ScanValueException('Invalid raw transaction hex');
  }
  return hex;
}

/// Throws [ScanValueException] unless [urCodes] contains a `ur:psbt/` code.
/// For scan flows that can only broadcast a UR PSBT (Litecoin, where the
/// signed transaction is extracted through MWEB): a scanned raw transaction
/// or anything else must fail loudly instead of returning as if it had been
/// broadcast.
void requireUrPsbtScan(List<String> urCodes) {
  if (urCodes.isEmpty) {
    throw const ScanValueException('No QR code got scanned');
  }
  if (!urCodes.any((code) => code.startsWith('ur:psbt/'))) {
    throw const ScanValueException(
      'Scanned value is not a ur:psbt code; nothing was broadcast',
    );
  }
}

/// Walks a raw transaction over its final bytes and returns its txid (double
/// SHA256 of the stripped serialization, scriptSig included) together with
/// the witness stack of each input. Returns null when the bytes do not parse
/// as exactly one transaction (for example MWEB hogex data after the
/// locktime).
///
/// This intentionally does not go through `BtcTransaction.fromRaw`, whose
/// parser skips the witness of nested-segwit (P2SH-P2WPKH) inputs and reads
/// the locktime from the witness bytes, corrupting both the re-serialized
/// hex and the txid.
({String txId, List<List<List<int>>> witnesses})? parseRawTransaction(String? hex) {
  try {
    final raw = BytesUtils.fromHexString(hex!);
    final isSegwit = raw[4] == 0 && raw[5] == 1;
    var cursor = isSegwit ? 6 : 4;
    final bodyStart = cursor;
    int readVarint() {
      final value = IntUtils.decodeVarint(raw.sublist(cursor, min(cursor + 9, raw.length)));
      cursor += value.item2;
      return value.item1;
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
    final body = raw.sublist(bodyStart, cursor);

    final witnesses = <List<List<int>>>[];
    for (var i = 0; isSegwit && i < inputCount; i++) {
      final stack = <List<int>>[];
      final itemCount = readVarint();
      for (var j = 0; j < itemCount; j++) {
        final length = readVarint();
        stack.add(raw.sublist(cursor, cursor + length));
        cursor += length;
      }
      witnesses.add(stack);
    }
    if (cursor + 4 != raw.length) return null;

    final hash =
        QuickCrypto.sha256DoubleHash([...raw.sublist(0, 4), ...body, ...raw.sublist(cursor)]);
    return (txId: BytesUtils.toHexString(hash.reversed.toList()), witnesses: witnesses);
  } catch (_) {
    return null;
  }
}
