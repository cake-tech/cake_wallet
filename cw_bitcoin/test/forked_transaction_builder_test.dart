import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/psbt/forked_transaction_builder.dart";
import "package:cw_bitcoin/psbt/transaction_builder.dart";
import "package:cw_bitcoin/psbt/v0_deserialize.dart";
import "package:flutter_test/flutter_test.dart";
import "package:ledger_bitcoin/psbt.dart";

// The account m/44'/145'/0' of the seed "abandon abandon ... about"
const _xpub = "xpub6ByHsPNSQXTWZ7PLESMY2FufyYWtLXagSUpMQq7Un96SiThZH2iJB1X7"
    "pwviH1WtKVeDP6K8d6xxFzzoaFzF3s8BKCZx8oEDdDkNnp4owAZ";

const _receivePrevious =
    "0200000001010101010101010101010101010101010101010101010101010101010101010100000000020100ffffff"
    "ff02d20400000000000017a91407070707070707070707070707070707070707078760ea0000000000001976a91408"
    "6a977c7dad32a56996af2ce90a727238d4899888ac00000000";
const _changePrevious =
    "0200000001020202020202020202020202020202020202020202020202020202020202020201000000020101ffffff"
    "ff01c8af0000000000001976a914ed8539f4ace957235abdf9c3c102be7ef74078cd88ac00000000";

String _hex(List<int> bytes) => BytesUtils.toHexString(bytes);

void main() {
  final account = Bip32Slip10Secp256k1.fromExtendedKey(_xpub);

  ECPublic key(String path) => ECPublic.fromBip32(account.derivePath(path).publicKey);

  final receive = key("0/0");
  final spent = key("1/3");
  final change = key("1/7");

  PublicKeyWithDerivationPath withPath(ECPublic key, String path) =>
      PublicKeyWithDerivationPath(key.toHex(), "m/44'/145'/0'/$path");

  final publicKeys = {
    receive.toP2pkhAddress().pubKeyHash(): withPath(receive, "0/0"),
    spent.toP2pkhAddress().pubKeyHash(): withPath(spent, "1/3"),
    change.toP2pkhAddress().pubKeyHash(): withPath(change, "1/7"),
  };

  PSBTReadyUtxoWithAddress input(ECPublic key, String rawTx, int vout, int value) {
    final address = key.toP2pkhAddress();
    final owner = publicKeys[address.pubKeyHash()]!;
    return PSBTReadyUtxoWithAddress(
      utxo: BitcoinUtxo(
        txHash: _hex(
          QuickCrypto.sha256DoubleHash(BytesUtils.fromHexString(rawTx)).reversed.toList(),
        ),
        value: BigInt.from(value),
        vout: vout,
        scriptType: address.type,
      ),
      rawTx: rawTx,
      ownerDetails: UtxoAddressDetails(publicKey: owner.publicKey, address: address),
      ownerDerivationPath: owner.derivationPath,
      ownerMasterFingerprint: Uint8List(4),
      ownerPublicKey: owner.publicKey,
    );
  }

  final inputs = [
    input(receive, _receivePrevious, 1, 60000),
    input(spent, _changePrevious, 0, 45000),
  ];

  PsbtV2 build(List<TxOutput> outputs) => PsbtV2()
    ..deserializeV0(
      buildForkedPsbt(
        inputs: inputs,
        outputs: outputs,
        publicKeys: publicKeys,
        masterFingerprint: Uint8List(4),
      ),
    );

  TxOutput output(BitcoinBaseAddress address, int amount, {bool isChange = false}) => TxOutput(
        amount: BigInt.from(amount),
        scriptPubKey: address.toScriptPubKey(),
        isChange: isChange,
      );

  group("buildForkedPsbt", () {
    final recipient = BitcoinCashAddress("bitcoincash:qqg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3zye3kwllue");
    final memo = TxOutput(
      amount: BigInt.zero,
      scriptPubKey:
          Script(script: ["OP_RETURN", BytesUtils.toHexString(StringUtils.encode("cupcake"))]),
    );
    final outputs = [
      output(recipient.baseAddress, 50000),
      memo,
      output(change.toP2pkhAddress(), 54400, isChange: true),
    ];

    test("tells the signer everything about the coins", () {
      final psbt = build(outputs);

      expect(psbt.getGlobalInputCount(), 2);
      for (var i = 0; i < 2; i++) {
        // The whole previous transaction, from which the signer reads the amount
        expect(_hex(psbt.getInputNonWitnessUtxo(i)!), inputs[i].rawTx);
        expect(_hex(psbt.getInputPreviousTxid(i).reversed.toList()), inputs[i].utxo.txHash);
        expect(psbt.getInputOutputIndex(i), inputs[i].utxo.vout);
        expect(psbt.getInputSighashType(i), 0x41);
        expect(psbt.getInputWitnessUtxo(i), isNull);
        expect(psbt.getInputFinalScriptsig(i), isNull);

        final (fingerprint, path) = psbt.getInputBip32Derivation(
          i,
          Uint8List.fromList(BytesUtils.fromHexString(inputs[i].ownerPublicKey)),
        )!;
        expect(fingerprint, [0, 0, 0, 0]);
        expect(path, BIPPath.fromString(inputs[i].ownerDerivationPath).toPathArray());
      }
    });

    test("keeps the order, the amounts and the memo", () {
      final psbt = build(outputs);

      expect(psbt.getGlobalOutputCount(), 3);
      expect([for (var i = 0; i < 3; i++) psbt.getOutputAmount(i)], [50000, 0, 54400]);
      expect(
        [for (var i = 0; i < 3; i++) _hex(psbt.getOutputScript(i))],
        outputs.map((o) => o.scriptPubKey.toHex()),
      );
      expect(_hex(psbt.getOutputScript(1)), "6a0763757063616b65");
    });

    // BtcTransaction.fromRaw fails up to 7 bytes, and from 76 bytes on the push has another opcode
    for (final (length, push) in [(1, "01"), (7, "07"), (8, "08"), (75, "4b"), (76, "4c4c")]) {
      test("reads back a memo of $length bytes", () {
        final text = "61" * length;
        final psbt = build([
          output(recipient.baseAddress, 50000),
          TxOutput(amount: BigInt.zero, scriptPubKey: Script(script: ["OP_RETURN", text])),
        ]);
        expect(_hex(psbt.getOutputScript(1)), "6a$push$text");
        expect(psbt.getOutputAmount(1), 0);
        expect(psbt.getGlobalFallbackLocktime(), 0);
      });
    }

    test("writes a token in front of the script", () {
      final token = CashToken(
        category: "905c7a59452f4d2bad9a5d4938dd1c3e08aa77148b34d42ec5d5b7e419216e70",
        amount: BigInt.from(1234),
        bitfield: CashTokenUtils.buildBitfield(hasAmount: true),
      );
      final script = Script(script: ["OP_HASH256", "33" * 32, "OP_EQUAL"]);
      final tokenOutputs = [
        // Neither a contract nor the address of somebody else has a key here
        for (final scriptPubKey in [
          script,
          recipient.baseAddress.toScriptPubKey(),
          change.toP2pkhAddress().toScriptPubKey(),
        ])
          TxOutput(amount: BigInt.from(1000), scriptPubKey: scriptPubKey, cashToken: token),
      ];
      final psbt = build(tokenOutputs);

      const prefix = "ef706e2119e4b7d5c52ed4348b1477aa083e1cdd38495d9aad2b4d2f45597a5c9010fdd204";
      expect(
        [for (var i = 0; i < 3; i++) _hex(psbt.getOutputScript(i))],
        tokenOutputs.map((o) => "$prefix${o.scriptPubKey.toHex()}"),
      );
      expect(
        [for (final map in psbt.outputMaps) map.keys.any((key) => key.startsWith("02"))],
        [false, false, true],
      );
    });

    test("names the key of the change and of nothing else", () {
      final psbt = build(outputs);

      final changeKey = Uint8List.fromList(BytesUtils.fromHexString(change.toHex()));
      final (_, path) = psbt.getOutputBip32Derivation(2, changeKey);
      expect(path, BIPPath.fromString("m/44'/145'/0'/1/7").toPathArray());

      const derivation = "02";
      expect(psbt.outputMaps[0].keys.where((k) => k.startsWith(derivation)), isEmpty);
      expect(psbt.outputMaps[1].keys.where((k) => k.startsWith(derivation)), isEmpty);
    });
  });
}
