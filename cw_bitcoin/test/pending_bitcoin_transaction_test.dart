import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/electrum.dart';
import 'package:cw_bitcoin/pending_bitcoin_transaction.dart';
import 'package:cw_bitcoin/psbt/utils.dart';
import 'package:cw_bitcoin/raw_transaction.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter_test/flutter_test.dart';

/// Nested-segwit (P2SH-P2WPKH) transaction, 215 bytes: one input whose
/// scriptSig pushes the redeem script, a two-item witness and locktime
/// 0x000ee3c5. Re-serializing the parsed transaction drops the witness, so
/// the broadcast hex and the txid must come from these raw bytes verbatim.
/// The expected txid is the double SHA256 of the 105-byte stripped
/// serialization, computed independently of this code.
const nestedHex =
    '02000000000101000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e'
    '1f01000000171600141111111111111111111111111111111111111111fdffffff0150c30000'
    '0000000016001422222222222222222222222222222222222222220248304544444444444444'
    '4444444444444444444444444444444444444444444444444444444444444444444444444444'
    '4444444444444444444444444444444444444444444444440121023333333333333333333333'
    '333333333333333333333333333333333333333333c5e30e00';
const nestedTxId = '4eec662eef6794eee36c456b4056ffc0c0492e0c5b4d68b8244252cf16989479';

/// Finalized PSBT v0 wrapping the same nested-segwit transaction: the
/// unsigned tx has an empty scriptSig, the input map carries the witness
/// UTXO, the final scriptSig (redeem-script push) and final script witness. Extracting it
/// yields exactly [nestedHex]. Hashing the unsigned tx instead gives
/// [unsignedTxId], which never matches the broadcast transaction.
const nestedPsbt =
    'cHNidP8BAFICAAAAAQABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4fAQAAAAD9////AVDDAAAA'
    'AAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiLF4w4AAAEBIKCGAQAAAAAAF6kUVVVVVVVVVVVVVVVVVVVV'
    'VVVVVVWHAQcXFgAUEREREREREREREREREREREREREREBCGwCSDBFRERERERERERERERERERERERERERE'
    'REREREREREREREREREREREREREREREREREREREREREREREREREREREREREREREREASECMzMzMzMzMzMz'
    'MzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMAAA==';
const unsignedTxId = '3246639e2b252e6b8ee35ce964fbcbf096e1863044340d37c630eb301caf76a8';

class _CapturingElectrumClient extends ElectrumClient {
  String? sent;

  @override
  Future<String> broadcastTransaction({
    required String transactionRaw,
    BasedUtxoNetwork? network,
    Function(int)? idCallback,
  }) async {
    sent = transactionRaw;
    return 'broadcast-ok';
  }
}

PendingBitcoinTransaction _pending(
  _CapturingElectrumClient electrum, {
  String? hexOverride,
  WalletType type = WalletType.bitcoin,
}) {
  final currency = type == WalletType.litecoin ? CryptoCurrency.ltc : CryptoCurrency.btc;
  return PendingBitcoinTransaction(
    BtcTransaction.fromRaw(nestedHex),
    type,
    accountIndex: 0,
    electrumClient: electrum,
    amount: Money.zero(currency),
    fee: Money.zero(currency),
    feeRate: '',
    hasChange: true,
    hexOverride: hexOverride,
    isViewOnly: false,
  );
}

void main() {
  group('nested-segwit raw override', () {
    for (final input in [nestedHex, nestedHex.toUpperCase(), ' 0x$nestedHex ']) {
      test('broadcasts exact bytes and txid for input variant', () async {
        final electrum = _CapturingElectrumClient();
        final tx = _pending(electrum, hexOverride: input);

        await tx.commit();

        // Byte-for-byte equality, witness included: not just the length.
        expect(electrum.sent, nestedHex);
        expect(tx.hex, nestedHex);
        expect(tx.id, nestedTxId);
      });
    }

    test('post-construction assignment normalizes and derives the txid', () async {
      final electrum = _CapturingElectrumClient();
      final tx = _pending(electrum);

      tx.hexOverride = nestedHex.toUpperCase();
      await tx.commit();

      expect(electrum.sent, nestedHex);
      expect(tx.id, nestedTxId);
    });

    test('litecoin regular transaction broadcasts exact bytes', () async {
      final electrum = _CapturingElectrumClient();
      final tx = _pending(electrum, hexOverride: nestedHex, type: WalletType.litecoin);

      await tx.commit();

      expect(electrum.sent, nestedHex);
      expect(tx.id, nestedTxId);
    });

    test('invalid hex throws before any broadcast', () {
      for (final bad in ['', '  ', '0x', 'abc', 'zz']) {
        final electrum = _CapturingElectrumClient();
        expect(
          () => _pending(electrum, hexOverride: bad),
          throwsA(isA<ScanValueException>()),
        );
        expect(electrum.sent, isNull);
      }
    });
  });

  group('normalizeRawTxHex', () {
    test('trims, lowercases and strips 0x', () {
      expect(normalizeRawTxHex(' 0XAB12 '), 'ab12');
      expect(normalizeRawTxHex(nestedHex.toUpperCase()), nestedHex);
    });

    test('rejects empty, odd-length and non-hex input', () {
      for (final bad in ['', '0x', 'abc', 'zz']) {
        expect(() => normalizeRawTxHex(bad), throwsA(isA<ScanValueException>()));
      }
    });
  });

  group('parseRawTransaction', () {
    test('txid and witness come from the raw bytes', () {
      final parsed = parseRawTransaction(nestedHex);
      expect(parsed?.txId, nestedTxId);
      expect(parsed?.witnesses.length, 1);
      expect(parsed?.witnesses.single.length, 2);
    });

    test('trailing bytes after the locktime do not parse (MWEB hogex)', () {
      expect(parseRawTransaction('${nestedHex}00'), isNull);
      expect(parseRawTransaction(null), isNull);
      expect(parseRawTransaction('zz'), isNull);
    });
  });

  group('payjoin session txid (nested-segwit)', () {
    test('finalized PSBT txid comes from the final bytes', () {
      expect(getFinalizedTxIdFromPsbtV0(nestedPsbt), nestedTxId);
      // The unsigned-tx hash is a different, never-broadcast txid.
      expect(getTxIdFromPsbtV0(nestedPsbt), unsignedTxId);
    });

    test('stored original txid: RAW and finalized PSBT agree', () {
      expect(storedOriginalTxId('RAW:$nestedHex'), nestedTxId);
      expect(storedOriginalTxId('RAW:${nestedHex.toUpperCase()}'), nestedTxId);
      expect(storedOriginalTxId(nestedPsbt), nestedTxId);
    });
  });

  group('requireUrPsbtScan (Litecoin scan)', () {
    test('accepts ur:psbt codes', () {
      expect(() => requireUrPsbtScan(['ur:psbt/1-2/abc']), returnsNormally);
      expect(() => requireUrPsbtScan(['ur:psbt/abc', 'ur:psbt/def']), returnsNormally);
    });

    test('raw transaction scan throws instead of silent success', () {
      for (final codes in [
        [nestedHex],
        ['cHNidP8BAFICAAAAAQABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4fAQAAAAD9////'],
        <String>[],
      ]) {
        expect(() => requireUrPsbtScan(codes), throwsA(isA<ScanValueException>()));
      }
    });
  });
}
