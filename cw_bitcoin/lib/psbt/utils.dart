import 'dart:convert';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_bitcoin/bitcoin_wallet.dart';
import 'package:cw_bitcoin/psbt/v0_deserialize.dart';
import 'package:cw_bitcoin/raw_transaction.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:ledger_bitcoin/psbt.dart';
import 'package:ledger_bitcoin/src/utils/uint8list_extension.dart';

/// The transaction in a payjoin session's stored original: a base64 PSBT v0
/// or `RAW:`-prefixed hex. Only its outputs are authoritative: the parsed
/// transaction's own txid is not (nested-segwit witness/locktime misparse,
/// empty scriptSigs in the unsigned PSBT tx), so use [storedOriginalTxId]
/// for the txid.
BtcTransaction storedOriginalTransaction(String data) {
  if (data.startsWith("RAW:")) {
    return BtcTransaction.fromRaw(normalizeRawTxHex(data.substring(4)));
  }
  final psbt = PsbtV2()..deserializeV0(base64.decode(data));
  return BtcTransaction.fromRaw(BytesUtils.toHexString(psbt.extractUnsignedTX(false)));
}

/// The txid the stored original will have (or already has) on chain,
/// derived from its final bytes so nested-segwit and legacy inputs — whose
/// scriptSig is part of the stripped serialization — hash correctly.
String storedOriginalTxId(String data) {
  if (data.startsWith("RAW:")) {
    final parsed = parseRawTransaction(normalizeRawTxHex(data.substring(4)));
    if (parsed == null) {
      throw const FormatException('Stored original raw transaction does not parse');
    }
    return parsed.txId;
  }
  try {
    // The stored original PSBT is signed and finalized, so its extracted
    // transaction is the broadcastable one.
    return getFinalizedTxIdFromPsbtV0(data);
  } catch (_) {
    // Not extractable (unfinalized): the unsigned-tx txid is the best
    // available estimate and is exact for native-segwit/taproot inputs.
    return getTxIdFromPsbtV0(data);
  }
}

/// The txid of a finalized PSBT v0, from the extracted transaction's final
/// bytes. Unlike [getTxIdFromPsbtV0] this is correct for nested-segwit and
/// legacy inputs, whose final scriptSig changes the stripped serialization.
String getFinalizedTxIdFromPsbtV0(String psbt) {
  final psbtV2 = PsbtV2()..deserializeV0(base64.decode(psbt));
  final rawHex = BytesUtils.toHexString(psbtV2.extract());
  final parsed = parseRawTransaction(rawHex);
  if (parsed == null) {
    throw const FormatException('Finalized PSBT did not extract to a parseable transaction');
  }
  return parsed.txId;
}

/// The txid of a PSBT v0's unsigned transaction. This is the final txid
/// only when every input's final scriptSig is empty (native segwit and
/// taproot). For an unfinalized proposal with nested-segwit or legacy
/// inputs the final scriptSigs are not all known yet, so the result is
/// provisional and will not match the broadcast transaction; use
/// [getFinalizedTxIdFromPsbtV0] once the PSBT is finalized.
String getTxIdFromPsbtV0(String psbt) {
  final psbtV2 = PsbtV2()..deserializeV0(base64.decode(psbt));

  // Txid is the hash of the stripped (non-witness) serialization
  // (BIP141). Passing getSegwit: false also skips the BIP144 marker,
  // which extractUnsignedTX would emit without a witness section —
  // BtcTransaction.fromRaw then misparses the trailing locktime bytes
  // as witness varints and throws a RangeError on larger txs.
  return BtcTransaction.fromRaw(
    BytesUtils.toHexString(psbtV2.extractUnsignedTX(false)),
  ).txId();
}

String getOutputAmountFromPsbt(String psbtV0, BitcoinWalletBase wallet) {
  printV(psbtV0);
  final psbt = PsbtV2()..deserializeV0(base64.decode(psbtV0));
  int amount = 0;
  for (var i = 0; i < psbt.getGlobalOutputCount(); i++) {
    final script = psbt.getOutputScript(i);
    if (wallet.isMine(Script.fromRaw(byteData: script))) {
      amount += psbt.getOutputAmount(i);
    }
  }
  return amount.toString();
}

String getReceiverNetAmountFromPsbt(String psbtV0, BitcoinWalletBase wallet) {
  final psbt = PsbtV2()..deserializeV0(base64.decode(psbtV0));

  int outputsToWallet = 0;
  for (var i = 0; i < psbt.getGlobalOutputCount(); i++) {
    final script = psbt.getOutputScript(i);
    if (wallet.isMine(Script.fromRaw(byteData: script))) {
      outputsToWallet += psbt.getOutputAmount(i);
    }
  }

  int inputsFromWallet = 0;
  for (var i = 0; i < psbt.getGlobalInputCount(); i++) {
    final witnessUtxo = psbt.getInputWitnessUtxo(i);
    if (witnessUtxo == null) continue;
    final scriptBytes = witnessUtxo.$2;
    if (wallet.isMine(Script.fromRaw(byteData: scriptBytes))) {
      inputsFromWallet += witnessUtxo.$1.readUint64LE(0);
    }
  }

  final net = outputsToWallet - inputsFromWallet;
  return net < 0 ? '0' : net.toString();
}

String getOutputAmountFromTx(String originalTx, BitcoinWalletBase wallet) {
  final tx = BtcTransaction.fromRaw(originalTx);
  BigInt amount = BigInt.zero;
  for (final output in tx.outputs) {
    if (wallet.isMine(output.scriptPubKey)) {
      amount += output.amount;
    }
  }
  printV(amount);
  return amount.toString();
}
