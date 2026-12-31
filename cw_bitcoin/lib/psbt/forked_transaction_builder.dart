import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/address_from_output.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/psbt/transaction_builder.dart";
import "package:ledger_bitcoin/psbt.dart";

/// A Bitcoin Cash payment as a PSBT for a device that holds the keys, such as Cupcake.
///
/// The [outputs] are taken as they are in the transaction, so that a memo stays in it.
Uint8List buildForkedPsbt({
  required List<PSBTReadyUtxoWithAddress> inputs,
  required List<TxOutput> outputs,
  required Map<String, PublicKeyWithDerivationPath> publicKeys,
  required Uint8List masterFingerprint,
}) {
  final psbt = PSBTTransactionBuild(inputs: inputs, outputs: []).psbt;

  for (var i = 0; i < inputs.length; i++) {
    psbt.setInputSighashType(i, BitcoinOpCodeConst.SIGHASH_ALL | BitcoinOpCodeConst.SIGHASH_FORKED);
  }

  psbt.setGlobalOutputCount(outputs.length);
  for (var i = 0; i < outputs.length; i++) {
    final output = outputs[i];
    psbt
      ..setOutputAmount(i, output.amount.toInt())
      ..setOutputScript(
        i,
        Uint8List.fromList([...?output.cashToken?.toBytes(), ...output.scriptPubKey.toBytes()]),
      );

    // An output with a token does not say that it is change, but then its key is known
    final mayBeChange = output.isChange ||
        (output.cashToken != null &&
            output.scriptPubKey.getAddressType() == P2pkhAddressType.p2pkh);
    if (!mayBeChange) continue;
    final changeKey = publicKeys[addressFromScript(output.scriptPubKey).pubKeyHash()];
    if (changeKey == null) continue;
    psbt.setOutputBip32Derivation(
      i,
      Uint8List.fromList(BytesUtils.fromHexString(changeKey.publicKey)),
      masterFingerprint,
      BIPPath.fromString(changeKey.derivationPath).toPathArray(),
    );
  }

  return psbt.asPsbtV0();
}
