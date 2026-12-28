import 'dart:typed_data';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_bitcoin/address_from_output.dart';
import 'package:cw_bitcoin/psbt/signer.dart' as psbt_signer;
import 'package:cw_bitcoin/psbt/v0_deserialize.dart';
import 'package:cw_bitcoin/psbt/v0_finalizer.dart';
import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:ledger_bitcoin/psbt.dart';

class PreparedExternalPsbt {
  const PreparedExternalPsbt({
    required this.finalizedPsbtHex,
    required this.transaction,
    required this.fee,
    required this.hasChange,
    required this.hasTaprootInputs,
    required this.utxos,
    required this.feeRateSatVb,
  });

  final String finalizedPsbtHex;
  final BtcTransaction transaction;
  final BigInt fee;
  final bool hasChange;
  final bool hasTaprootInputs;
  final List<psbt_signer.UtxoWithPrivateKey> utxos;
  final int feeRateSatVb;
}

const _maxFeePercentOfDeposit = 10;
final _maxFeeSats = BigInt.from(1000000);

PreparedExternalPsbt prepareExternalPsbt({
  required String psbtHex,
  required List<psbt_signer.UtxoWithPrivateKey> walletUtxos,
  required Set<String> ownAddresses,
  required BasedUtxoNetwork network,
  String? expectedAddress,
  required BigInt expectedAmount,
}) {
  if (network != BitcoinNetwork.mainnet) {
    throw const TransactionGenerationException(
      "External PSBT signing is only supported on Bitcoin mainnet",
    );
  }
  if (expectedAmount <= BigInt.zero) {
    throw const TransactionGenerationException(
      "External PSBT expected deposit amount must be positive",
    );
  }

  final psbt = _parsePsbt(psbtHex);
  final expectedScript = expectedAddress == null ? null : _addressScript(expectedAddress);
  final inputCount = psbt.getGlobalInputCount();
  final outputCount = psbt.getGlobalOutputCount();
  if (inputCount == 0) {
    throw const TransactionGenerationException("External PSBT has no inputs");
  }
  if (outputCount == 0) {
    throw const TransactionGenerationException("External PSBT has no outputs");
  }

  final matchedUtxos = <psbt_signer.UtxoWithPrivateKey>[];
  BigInt totalInput = BigInt.zero;
  for (var i = 0; i < inputCount; i++) {
    final txid = BytesUtils.toHexString(psbt.getInputPreviousTxid(i).reversed.toList());
    final vout = psbt.getInputOutputIndex(i);
    psbt_signer.UtxoWithPrivateKey? walletUtxo;
    for (final utxo in walletUtxos) {
      if (utxo.utxo.txHash.toLowerCase() == txid.toLowerCase() && utxo.utxo.vout == vout) {
        walletUtxo = utxo;
        break;
      }
    }
    if (walletUtxo == null) {
      throw TransactionGenerationException(
        "External PSBT input $i does not match a wallet UTXO",
      );
    }

    final ownerAddress = walletUtxo.ownerDetails.address.toAddress(network);
    if (!ownAddresses.contains(ownerAddress)) {
      throw TransactionGenerationException(
        "External PSBT input $i does not belong to this wallet",
      );
    }
    final walletScript = walletUtxo.ownerDetails.address.toScriptPubKey().toBytes();
    final witnessUtxo = psbt.getInputWitnessUtxo(i);
    final nonWitnessUtxo = psbt.getInputNonWitnessUtxo(i);
    if (witnessUtxo == null && nonWitnessUtxo == null) {
      throw TransactionGenerationException(
        "External PSBT input $i has no previous output",
      );
    }

    BigInt? previousAmount;
    if (witnessUtxo != null) {
      final amount = BigintUtils.fromBytes(witnessUtxo.$1, byteOrder: Endian.little);
      final script = witnessUtxo.$2;
      _validatePreviousOutput(
        inputIndex: i,
        amount: amount,
        script: script,
        walletAmount: walletUtxo.utxo.value,
        walletScript: walletScript,
        network: network,
        ownerAddress: ownerAddress,
      );
      previousAmount = amount;
    }
    if (nonWitnessUtxo != null) {
      final previousTx = _parsePreviousTransaction(nonWitnessUtxo, txid, i);
      if (vout >= previousTx.outputs.length) {
        throw TransactionGenerationException(
          "External PSBT input $i references a missing previous output",
        );
      }
      final output = previousTx.outputs[vout];
      _validatePreviousOutput(
        inputIndex: i,
        amount: output.amount,
        script: output.scriptPubKey.toBytes(),
        walletAmount: walletUtxo.utxo.value,
        walletScript: walletScript,
        network: network,
        ownerAddress: ownerAddress,
      );
      if (previousAmount != null && previousAmount != output.amount) {
        throw TransactionGenerationException(
          "External PSBT input $i has inconsistent previous outputs",
        );
      }
      previousAmount = output.amount;
    }

    totalInput += previousAmount!;
    matchedUtxos.add(walletUtxo);
  }

  var foundExpected = false;
  var hasChange = false;
  var foundDataOutput = false;
  BigInt totalOutput = BigInt.zero;
  for (var i = 0; i < outputCount; i++) {
    final scriptBytes = psbt.getOutputScript(i);
    final amount = BigInt.from(psbt.getOutputAmount(i));
    totalOutput += amount;
    if (scriptBytes.isNotEmpty && scriptBytes[0] == 0x6a) {
      _validateDataOutput(scriptBytes, amount, i);
      if (foundDataOutput) {
        throw const TransactionGenerationException(
          "External PSBT has multiple data outputs",
        );
      }
      foundDataOutput = true;
      continue;
    }
    if (expectedScript != null && BytesUtils.bytesEqual(scriptBytes, expectedScript)) {
      if (amount != expectedAmount) {
        throw const TransactionGenerationException(
          "External PSBT deposit output amount does not match the expected amount",
        );
      }
      if (foundExpected) {
        throw const TransactionGenerationException(
          "External PSBT has multiple expected deposit outputs",
        );
      }
      foundExpected = true;
      continue;
    }
    final outputAddress = addressFromOutputScript(
      Script.fromRaw(byteData: scriptBytes),
      network,
    );
    if (outputAddress.isNotEmpty && ownAddresses.contains(outputAddress)) {
      hasChange = true;
      continue;
    }
    if (expectedScript != null || outputAddress.isEmpty) {
      throw TransactionGenerationException(
        "External PSBT output $i is not the expected deposit or wallet change",
      );
    }
    if (amount != expectedAmount) {
      throw const TransactionGenerationException(
        "External PSBT deposit output amount does not match the expected amount",
      );
    }
    if (foundExpected) {
      throw const TransactionGenerationException(
        "External PSBT has multiple expected deposit outputs",
      );
    }
    foundExpected = true;
  }
  if (!foundExpected) {
    throw const TransactionGenerationException(
      "External PSBT has no expected deposit output",
    );
  }

  final fee = totalInput - totalOutput;
  if (fee <= BigInt.zero) {
    throw const TransactionGenerationException(
      "External PSBT fee must be positive",
    );
  }
  final maxRelativeFee = expectedAmount * BigInt.from(_maxFeePercentOfDeposit) ~/ BigInt.from(100);
  if (fee > maxRelativeFee || fee > _maxFeeSats) {
    throw const TransactionGenerationException(
      "External PSBT fee exceeds the allowed maximum",
    );
  }

  final unsignedBefore = psbt_signer.PsbtSigner(psbt).extractUnsignedTX(getSegwit: false);
  final unsignedTx = BtcTransaction.fromRaw(BytesUtils.toHexString(unsignedBefore));
  psbt_signer.PsbtSigner(psbt).signWithUTXOSync(matchedUtxos, (digest, utxo, privateKey, sighash) {
    if (utxo.utxo.isP2tr()) {
      return privateKey.signTapRoot(
        digest,
        sighash: sighash,
        tweak: utxo.utxo.isSilentPayment != true,
      );
    }
    return privateKey.signInput(digest, sigHash: sighash);
  });
  psbt.finalizeV0();
  for (var i = 0; i < inputCount; i++) {
    var finalized = psbt.getInputFinalScriptsig(i)?.isNotEmpty ?? false;
    if (!finalized) {
      try {
        finalized = psbt.getInputFinalScriptwitness(i).isNotEmpty;
      } catch (_) {}
    }
    if (!finalized) {
      throw TransactionGenerationException(
        "External PSBT input $i could not be finalized",
      );
    }
  }

  if (!BytesUtils.bytesEqual(psbt_signer.PsbtSigner(psbt).extractUnsignedTX(getSegwit: false), unsignedBefore)) {
    throw const TransactionGenerationException(
      "External PSBT unsigned transaction changed while signing",
    );
  }
  final finalizedBytes = psbt.extract();
  final transaction = BtcTransaction.fromRaw(BytesUtils.toHexString(finalizedBytes));
  _validateUnsignedTransactionUnchanged(unsignedTx, transaction);
  _validateOutputScriptsPreserved(transaction, psbt, outputCount);

  final vsize = transaction.getVSize();
  final feeRate = vsize > 0
      ? ((fee + BigInt.from(vsize) - BigInt.one) ~/ BigInt.from(vsize)).toInt()
      : 0;
  return PreparedExternalPsbt(
    finalizedPsbtHex: BytesUtils.toHexString(psbt.asPsbtV0()),
    transaction: transaction,
    fee: fee,
    hasChange: hasChange,
    hasTaprootInputs: matchedUtxos.any((utxo) => utxo.utxo.isP2tr()),
    utxos: matchedUtxos,
    feeRateSatVb: feeRate,
  );
}

PsbtV2 _parsePsbt(String psbtHex) {
  final List<int> bytes;
  try {
    if (psbtHex.isEmpty || psbtHex.length.isOdd) {
      throw const FormatException();
    }
    bytes = BytesUtils.fromHexString(psbtHex);
  } catch (_) {
    throw const TransactionGenerationException("External PSBT is not valid hex");
  }
  final v0 = PsbtV2();
  try {
    v0.deserializeV0(Uint8List.fromList(bytes));
  } catch (_) {
    final v2 = PsbtV2();
    try {
      v2.deserialize(Uint8List.fromList(bytes));
      return v2;
    } catch (_) {
      throw const TransactionGenerationException("External PSBT could not be decoded");
    }
  }
  final rawUnsigned = v0.globalMap["00"];
  if (rawUnsigned == null) {
    throw const TransactionGenerationException(
      "External PSBT raw unsigned transaction is missing",
    );
  }
  final rebuilt = psbt_signer.PsbtSigner(v0).extractUnsignedTX(getSegwit: false);
  if (!BytesUtils.bytesEqual(rebuilt, rawUnsigned)) {
    throw const TransactionGenerationException(
      "External PSBT raw unsigned transaction does not match its parsed fields",
    );
  }
  return v0;
}

// Only a direct push (1-75 data bytes) is safe here: 76-80 byte payloads need
// OP_PUSHDATA1, which this library corrupts when re-encoding scripts.
void _validateDataOutput(List<int> script, BigInt amount, int index) {
  if (amount != BigInt.zero) {
    throw TransactionGenerationException(
      "External PSBT data output $index must have zero value",
    );
  }
  if (script.length < 2 ||
      script[0] != 0x6a ||
      script[1] < 0x01 ||
      script[1] > 0x4b ||
      script.length != 2 + script[1]) {
    throw TransactionGenerationException(
      "External PSBT data output $index must be OP_RETURN with one direct push of 1-75 bytes",
    );
  }
  if (script[1] == 1) {
    final data = script[2];
    if ((data >= 0x01 && data <= 0x10) || data == 0x81) {
      throw TransactionGenerationException(
        "External PSBT data output $index uses a non-minimal push",
      );
    }
  }
}

void _validateOutputScriptsPreserved(
  BtcTransaction transaction,
  PsbtV2 psbt,
  int outputCount,
) {
  for (var i = 0; i < outputCount; i++) {
    if (!BytesUtils.bytesEqual(
      transaction.outputs[i].scriptPubKey.toBytes(),
      psbt.getOutputScript(i),
    )) {
      throw TransactionGenerationException(
        "External PSBT output $i script changed while signing",
      );
    }
  }
}

Uint8List _addressScript(String address) {
  try {
    return Uint8List.fromList(
      BitcoinAddress(address, network: BitcoinNetwork.mainnet).baseAddress.toScriptPubKey().toBytes(),
    );
  } catch (_) {
    throw const TransactionGenerationException("External PSBT expected address is invalid");
  }
}

BtcTransaction _parsePreviousTransaction(List<int> raw, String txid, int inputIndex) {
  try {
    final transaction = BtcTransaction.fromRaw(BytesUtils.toHexString(raw));
    if (transaction.txId().toLowerCase() != txid.toLowerCase()) {
      throw TransactionGenerationException(
        "External PSBT input $inputIndex previous transaction does not match its outpoint",
      );
    }
    return transaction;
  } on TransactionGenerationException {
    rethrow;
  } catch (_) {
    throw TransactionGenerationException(
      "External PSBT input $inputIndex previous transaction could not be decoded",
    );
  }
}

void _validatePreviousOutput({
  required int inputIndex,
  required BigInt amount,
  required List<int> script,
  required BigInt walletAmount,
  required List<int> walletScript,
  required BasedUtxoNetwork network,
  required String ownerAddress,
}) {
  final derivedAddress = addressFromOutputScript(
    Script.fromRaw(byteData: script),
    network,
  );
  if (derivedAddress != ownerAddress ||
      !BytesUtils.bytesEqual(script, walletScript) ||
      amount != walletAmount) {
    throw TransactionGenerationException(
      "External PSBT input $inputIndex previous output does not match the wallet UTXO",
    );
  }
}

void _validateUnsignedTransactionUnchanged(
  BtcTransaction unsignedTx,
  BtcTransaction signedTx,
) {
  if (!BytesUtils.bytesEqual(unsignedTx.version, signedTx.version) ||
      !BytesUtils.bytesEqual(unsignedTx.locktime, signedTx.locktime) ||
      unsignedTx.inputs.length != signedTx.inputs.length ||
      unsignedTx.outputs.length != signedTx.outputs.length) {
    throw const TransactionGenerationException(
      "External PSBT unsigned transaction changed while signing",
    );
  }
  for (var i = 0; i < unsignedTx.inputs.length; i++) {
    final before = unsignedTx.inputs[i];
    final after = signedTx.inputs[i];
    if (before.txId != after.txId ||
        before.txIndex != after.txIndex ||
        !BytesUtils.bytesEqual(before.sequence, after.sequence)) {
      throw const TransactionGenerationException(
        "External PSBT unsigned transaction changed while signing",
      );
    }
  }
  for (var i = 0; i < unsignedTx.outputs.length; i++) {
    final before = unsignedTx.outputs[i];
    final after = signedTx.outputs[i];
    if (before.amount != after.amount ||
        !BytesUtils.bytesEqual(before.scriptPubKey.toBytes(), after.scriptPubKey.toBytes())) {
      throw const TransactionGenerationException(
        "External PSBT unsigned transaction changed while signing",
      );
    }
  }
}
