import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/psbt/transaction_builder.dart";
import "package:cw_bitcoin/psbt/v0_deserialize.dart";
import "package:flutter_test/flutter_test.dart";
import "package:ledger_bitcoin/psbt.dart";

const _previous =
    "0200000001020202020202020202020202020202020202020202020202020202020202020201000000020101ffffff"
    "ff01c8af0000000000001976a914ed8539f4ace957235abdf9c3c102be7ef74078cd88ac00000000";

void main() {
  test("a Bitcoin PSBT reads back as it was built", () {
    final account = Bip32Slip10Secp256k1.fromSeed(List.filled(32, 7)).derivePath("m/84'/0'/0'");
    ECPublic key(String path) => ECPublic.fromBip32(account.derivePath(path).publicKey);

    final owners = [(key("0/0"), "0/0", 0, 45000), (key("1/3"), "1/3", 7, 600000)];
    final recipient = key("0/9").toP2pkhAddress();
    final change = key("1/4").toP2wpkhAddress();

    final built = PSBTTransactionBuild(
      inputs: [
        for (final (owner, path, vout, value) in owners)
          PSBTReadyUtxoWithAddress(
            utxo: BitcoinUtxo(
              txHash: "1f" * 31 + "0$vout",
              value: BigInt.from(value),
              vout: vout,
              scriptType: SegwitAddresType.p2wpkh,
            ),
            rawTx: _previous,
            ownerDetails:
                UtxoAddressDetails(publicKey: owner.toHex(), address: owner.toP2wpkhAddress()),
            ownerDerivationPath: "m/84'/0'/0'/$path",
            ownerMasterFingerprint: Uint8List.fromList([1, 2, 3, 4]),
            ownerPublicKey: owner.toHex(),
          ),
      ],
      outputs: [
        PSBTReadyBitcoinOutput(address: recipient, value: BigInt.from(500000)),
        PSBTReadyBitcoinOutput(
          address: change,
          value: BigInt.from(144000),
          isChange: true,
          changeDerivationPath: "m/84'/0'/0'/1/4",
          changeMasterFingerprint: Uint8List.fromList([1, 2, 3, 4]),
          changePublicKey: key("1/4").toHex(),
        ),
      ],
      locktime: 800000,
    ).psbt;

    final read = PsbtV2()..deserializeV0(built.asPsbtV0());

    expect(read.getGlobalTxVersion(), 2);
    expect(read.getGlobalFallbackLocktime(), 800000);

    expect(read.getGlobalInputCount(), 2);
    for (final (i, (owner, _, vout, value)) in owners.indexed) {
      expect(read.getInputPreviousTxid(i), built.getInputPreviousTxid(i));
      expect(read.getInputOutputIndex(i), vout);
      expect(read.getInputSequence(i), 0xfffffffd);
      expect(read.getInputNonWitnessUtxo(i), BytesUtils.fromHexString(_previous));

      final (amount, script) = read.getInputWitnessUtxo(i)!;
      expect(ByteData.sublistView(amount).getUint64(0, Endian.little), value);
      expect(script, owner.toP2wpkhAddress().toScriptPubKey().toBytes());
    }

    expect(read.getGlobalOutputCount(), 2);
    expect(
      [for (var i = 0; i < 2; i++) read.getOutputAmount(i)],
      [500000, 144000],
    );
    expect(read.getOutputScript(0), recipient.toScriptPubKey().toBytes());
    expect(read.getOutputScript(1), change.toScriptPubKey().toBytes());

    // Everything else in the maps, such as the derivation paths, comes back too
    expect(read.asPsbtV0(), built.asPsbtV0());
  });
}
