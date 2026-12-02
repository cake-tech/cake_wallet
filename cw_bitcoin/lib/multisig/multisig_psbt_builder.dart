import 'dart:typed_data';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:convert/convert.dart';
import 'package:cw_bitcoin/multisig/multisig_address_derivation.dart';
import 'package:cw_bitcoin/multisig/multisig_config.dart';
import 'package:ledger_bitcoin/psbt.dart';

/// One coin being spent from the multisig, located by its derivation slot.
class MultisigPsbtInput {

  MultisigPsbtInput({
    required this.utxo,
    required this.rawTxHex,
    required this.branch,
    required this.index,
  });
  final BitcoinUtxo utxo;
  final String rawTxHex;

  /// 0 = receive branch, 1 = change branch.
  final int branch;
  final int index;
}

/// Builds a PSBTv2 spending k-of-n P2WSH multisig inputs, with everything a
/// Ledger (or any BIP-174 signer) needs: witness script, witness+non-witness
/// utxo, and a bip32Derivation entry for EVERY cosigner. Change outputs get
/// output-side derivations + witness script so the device can verify they
/// belong to the same wallet policy and not display them as spends.
class MultisigPsbtBuilder {
  MultisigPsbtBuilder({required this.config, required this.derivation});

  final BitcoinMultisigConfig config;
  final MultisigAddressDerivation derivation;

  PsbtV2 build({
    required List<MultisigPsbtInput> inputs,
    required List<BitcoinOutput> outputs,

    /// outputIndex -> address index on the change branch, for outputs that
    /// return to this wallet.
    Map<int, int> changeOutputIndexes = const {},
    bool enableRBF = true,
  }) {
    final psbt = PsbtV2();
    psbt.setGlobalTxVersion(2);
    psbt.setGlobalInputCount(inputs.length);
    psbt.setGlobalOutputCount(outputs.length);

    for (var i = 0; i < inputs.length; i++) {
      final input = inputs[i];

      psbt.setInputPreviousTxId(
          i, Uint8List.fromList(hex.decode(input.utxo.txHash).reversed.toList()));
      psbt.setInputOutputIndex(i, input.utxo.vout);
      psbt.setInputSequence(i, enableRBF ? 0xfffffffd : 0xffffffff);

      psbt.setInputNonWitnessUtxo(i, Uint8List.fromList(hex.decode(input.rawTxHex)));

      final witnessScript = derivation.multisigAt(input.branch, input.index).multiSigScript;
      final scriptPubKey =
      P2wshAddress.fromRedeemScript(script: witnessScript).toScriptPubKey();

      psbt.setInputWitnessUtxo(i, Uint8List.fromList(bigIntToUint64LE(input.utxo.value)),
          Uint8List.fromList(scriptPubKey.toBytes()));
      psbt.setInputWitnessScript(i, Uint8List.fromList(witnessScript.toBytes()));

      _setBip32Derivations(
        input.branch,
        input.index,
            (pubkey, fingerprint, path) => psbt.setInputBip32Derivation(i, pubkey, fingerprint, path),
      );
    }

    for (var i = 0; i < outputs.length; i++) {
      final output = outputs[i];
      psbt.setOutputScript(i, Uint8List.fromList(output.address.toScriptPubKey().toBytes()));
      psbt.setOutputAmount(i, output.value.toInt());

      final changeIndex = changeOutputIndexes[i];
      if (changeIndex != null) {
        final witnessScript = derivation.multisigAt(1, changeIndex).multiSigScript;
        psbt.setOutputWitnessScript(i, Uint8List.fromList(witnessScript.toBytes()));
        _setBip32Derivations(
          1,
          changeIndex,
              (pubkey, fingerprint, path) =>
              psbt.setOutputBip32Derivation(i, pubkey, fingerprint, path),
        );
      }
    }

    return psbt;
  }

  void _setBip32Derivations(int branch, int index,
      void Function(Uint8List pubkey, Uint8List fingerprint, List<int> path) setter) {
    final pubkeys = derivation.publicKeysInCosignerOrderAt(branch, index);
    for (var c = 0; c < config.signers.length; c++) {
      final cosigner = config.signers[c];
      final fullPath = '${cosigner.derivationPath}/$branch/$index';
      setter(
        Uint8List.fromList(hex.decode(pubkeys[c])),
        Uint8List.fromList(hex.decode(cosigner.masterFingerprint)),
        BIPPath.fromString(fullPath).toPathArray(),
      );
    }
  }
}
