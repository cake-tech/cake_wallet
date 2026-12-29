import "dart:async";
import "dart:convert";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/hardware/bitcoin_hardware_wallet_service.dart";
import "package:cw_bitcoin/multisig/multisig_config.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/hardware/hardware_wallet_service.dart";
import "package:cw_core/multisig/multisig_config.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter/foundation.dart";
import "package:ledger_bitcoin/psbt.dart";
import "package:ledger_bitcoin/src/utils/uint8list_extension.dart" as ext;
import "package:trezor_flutter/trezor_flutter.dart" as sdk;

class BitcoinTrezorService extends HardwareWalletService with BitcoinHardwareWalletService {
  BitcoinTrezorService(this.client) : _trezorBitcoin = sdk.TrezorBitcoin(client);

  final sdk.TrezorClient client;
  final sdk.TrezorBitcoin _trezorBitcoin;

  @override
  Future<Uint8List> getMasterFingerprint() async {
    final publicKey = await _trezorBitcoin.getPublicKey(derivationPath: "m/84'/0'/0'");
    final fingerprintBuffer = ByteData(4)..setUint32(0, publicKey.$2);
    return fingerprintBuffer.buffer.asUint8List();
  }

  @override
  Future<List<BitcoinHardwareAccountData>> getAvailableAccounts({
    int index = 0,
    int limit = 5,
  }) async {
    final accounts = <BitcoinHardwareAccountData>[];
    final indexRange = List.generate(limit, (i) => i + index);
    final fingerprint = await getMasterFingerprint();

    for (final i in indexRange) {
      final derivationPath = "m/84'/0'/$i'";
      final xPub =
          await _trezorBitcoin.getPublicKey(derivationPath: derivationPath, ignoreXpubMagic: true);
      final hd = Bip32Slip10Secp256k1.fromExtendedKey(xPub.$1).childKey(Bip32KeyIndex(0));

      final address = generateP2WPKHAddress(hd: hd, index: 0, network: BitcoinNetwork.mainnet);

      accounts.add(
        BitcoinHardwareAccountData(
          address: address,
          accountIndex: i,
          derivationPath: derivationPath,
          xpub: xPub.$1,
          masterFingerprint: fingerprint,
        ),
      );
    }

    return accounts;
  }

  @override
  Future<MultisigSigner> getMultisigSigner({int account = 0}) async {
    final derivationPath = "m/48'/0'/$account'/2'";

    final xPub =
        await _trezorBitcoin.getPublicKey(derivationPath: derivationPath, ignoreXpubMagic: true);
    final fingerprintBuffer = ByteData(4)..setUint32(0, xPub.$2);
    final masterFingerprint = hex.encode(fingerprintBuffer.buffer.asUint8List());

    return BitcoinMultisigSigner(
      xPub: xPub.$1,
      masterFingerprint: masterFingerprint,
      derivationPath: derivationPath,
      name: client.connection.device.name,
      hardwareWalletType: HardwareWalletType.trezor,
    );
  }

  @override
  Future<Uint8List> signTransaction({required String transaction}) async {
    final psbt = PsbtV2()..deserialize(base64Decode(transaction));
    final masterFingerprint = await getMasterFingerprint();

    final inputs = <sdk.TrezorTxInput>[];
    final prevTxs = <String, sdk.TrezorPrevTx>{};

    final inputCount = psbt.getGlobalInputCount();
    for (var i = 0; i < inputCount; i++) {
      final rawPrevTx = psbt.getInputNonWitnessUtxo(i);
      if (rawPrevTx == null) {
        throw StateError("PSBT input $i is missing its previous transaction");
      }
      final prevTx = BtcTransaction.fromRaw(hex.encode(rawPrevTx));
      final vout = psbt.getInputOutputIndex(i);

      final txidBytes = psbt.getInputPreviousTxid(i).reversed.toList();

      final pubkey = _firstDerivationPubkey(psbt.inputMaps[i], "06");
      if (pubkey == null) {
        throw StateError("PSBT input $i is missing its BIP32 derivation");
      }

      final derivation = psbt.getInputBip32Derivation(i, pubkey)!;
      final path = derivation.$2;

      if (!listEquals(derivation.$1, masterFingerprint)) {
        throw ArgumentError("Fingerprint mismatch with the PSBT");
      }

      inputs.add(
        sdk.TrezorTxInput(
          addressPath: path,
          prevHash: txidBytes,
          prevIndex: vout,
          amount: prevTx.outputs[vout].amount.toInt(),
          sequence: psbt.getInputSequence(i),
          scriptType: "SPENDWITNESS",
        ),
      );

      prevTxs[hex.encode(txidBytes)] = _toTrezorPrevTx(prevTx);
    }

    final outputs = <sdk.TrezorTxOutput>[];
    final outputCount = psbt.getGlobalOutputCount();
    for (var i = 0; i < outputCount; i++) {
      final amount = psbt.getOutputAmount(i);

      // An output carrying our own BIP32 derivation is change: identify it
      // by path so the device verifies it internally instead of displaying
      // it as a payment.
      final changePubkey = _firstDerivationPubkey(psbt.outputMaps[i], "02");
      if (changePubkey != null) {
        final (fingerprint, path) = psbt.getOutputBip32Derivation(i, changePubkey);
        if (listEquals(fingerprint, masterFingerprint)) {
          outputs.add(
            sdk.TrezorTxOutput(
              addressPath: path,
              amount: amount,
              scriptType: "PAYTOWITNESS",
            ),
          );
          continue;
        }
      }

      final script = Script.fromRaw(byteData: psbt.getOutputScript(i));
      outputs.add(
        sdk.TrezorTxOutput(
          address: script.toAddress(),
          amount: amount,
          scriptType: "PAYTOADDRESS",
        ),
      );
    }

    final signed = await _trezorBitcoin.signTransaction(
      inputs: inputs,
      outputs: outputs,
      prevTxs: prevTxs,
      version: psbt.getGlobalTxVersion(),
      lockTime: psbt.getGlobalFallbackLocktime() ?? 0,
    );

    return signed.serializedTx;
  }

  @override
  Future<Uint8List> signMessage({required Uint8List message, String? derivationPath}) =>
      _trezorBitcoin.signMessage(
        derivationPath: derivationPath ?? "m/84'/0'/0'/0/0",
        message: message,
      );

  sdk.TrezorPrevTx _toTrezorPrevTx(BtcTransaction prevTx) => sdk.TrezorPrevTx(
        meta: sdk.TrezorPrevTxMeta(
          version: Uint8List.fromList(prevTx.version).readUint32LE(0),
          lockTime: Uint8List.fromList(prevTx.locktime).readUint32LE(0),
          inputsCount: prevTx.inputs.length,
          outputsCount: prevTx.outputs.length,
        ),
        inputs: prevTx.inputs
            .map(
              (e) => sdk.TrezorPrevInput(
                prevHash: hex.decode(e.txId),
                prevIndex: e.txIndex,
                scriptSig: e.scriptSig.toBytes(),
                sequence: Uint8List.fromList(e.sequence).readUint32LE(0),
              ),
            )
            .toList(),
        outputs: prevTx.outputs
            .map(
              (e) => sdk.TrezorPrevOutput(
                amount: e.amount.toInt(),
                scriptPubkey: e.scriptPubKey.toBytes(),
              ),
            )
            .toList(),
      );

  /// Finds the pubkey and full path of the BIP32-derivation record in [map]
  /// ([keyTypeHex] `06` for inputs, `02` for outputs) that belongs to [fingerprint].
  (Uint8List, List<int>)? _ownDerivation(
    Map<String, Uint8List> map,
    String keyTypeHex,
    List<int> fingerprint,
    (Uint8List, List<int>)? Function(Uint8List pubkey) getDerivation,
  ) {
    for (final key in map.keys.where((mapKey) => mapKey.startsWith(keyTypeHex))) {
      final pubkey = Uint8List.fromList(hex.decode(key.substring(2)));
      final derivation = getDerivation(pubkey);
      if (derivation != null && listEquals(derivation.$1, fingerprint)) {
        return (pubkey, derivation.$2);
      }
    }
    return null;
  }

  /// Extracts the pubkey from the first BIP32-derivation record
  /// ([keyTypeHex] `06` for inputs, `02` for outputs) of a PSBT key-value map.
  Uint8List? _firstDerivationPubkey(Map<String, Uint8List> map, String keyTypeHex) {
    final key = map.keys.where((mapKey) => mapKey.startsWith(keyTypeHex)).firstOrNull;
    return key != null ? Uint8List.fromList(hex.decode(key.substring(2))) : null;
  }

  @override // Trezor does not need to register a policy
  Future<String?> registerWalletPolicy(BitcoinMultisigConfig config, String walletName) async =>
      null;

  @override
  Future<PsbtV2> signMultisigTransaction(
    PsbtV2 psbt,
    BitcoinMultisigConfig config,
    String masterFingerprint,
  ) async {
    final fingerprint = hex.decode(masterFingerprint);
    final nodes = config.signers.map((s) => sdk.TrezorHDNode.fromXpub(s.xPub)).toList();
    final signer = config.signers.firstWhere((s) => s.masterFingerprint == masterFingerprint);
    final accountDepth = BIPPath.fromString(signer.derivationPath).toPathArray().length;

    final inputs = <sdk.TrezorTxInput>[];
    final ownPubkeys = <Uint8List>[];
    final prevTxs = <String, sdk.TrezorPrevTx>{};

    final inputCount = psbt.getGlobalInputCount();
    for (var i = 0; i < inputCount; i++) {
      final rawPrevTx = psbt.getInputNonWitnessUtxo(i);
      if (rawPrevTx == null) {
        throw StateError("PSBT input $i is missing its previous transaction");
      }

      final prevTx = BtcTransaction.fromRaw(hex.encode(rawPrevTx));
      final vout = psbt.getInputOutputIndex(i);
      final txidBytes = psbt.getInputPreviousTxid(i).reversed.toList();

      final own = _ownDerivation(
        psbt.inputMaps[i],
        "06",
        fingerprint,
        (pubkey) => psbt.getInputBip32Derivation(i, pubkey),
      );
      if (own == null) {
        throw StateError("PSBT input $i has no BIP32 derivation for $masterFingerprint");
      }
      ownPubkeys.add(own.$1);

      inputs.add(
        sdk.TrezorTxInput(
          addressPath: own.$2,
          prevHash: txidBytes,
          prevIndex: vout,
          amount: prevTx.outputs[vout].amount.toInt(),
          sequence: psbt.getInputSequence(i),
          scriptType: "SPENDWITNESS",
          multisig: sdk.TrezorMultisig(
            nodes: nodes,
            addressPath: own.$2.sublist(accountDepth),
            m: config.threshold,
          ),
        ),
      );

      prevTxs[hex.encode(txidBytes)] = _toTrezorPrevTx(prevTx);
    }

    final outputs = <sdk.TrezorTxOutput>[];
    final outputCount = psbt.getGlobalOutputCount();
    for (var i = 0; i < outputCount; i++) {
      final change = _ownDerivation(
        psbt.outputMaps[i],
        "02",
        fingerprint,
        (pubkey) => psbt.getOutputBip32Derivation(i, pubkey),
      );
      if (change != null) {
        outputs.add(
          sdk.TrezorTxOutput(
            addressPath: change.$2,
            amount: psbt.getOutputAmount(i),
            scriptType: "PAYTOWITNESS",
            multisig: sdk.TrezorMultisig(
              nodes: nodes,
              addressPath: change.$2.sublist(accountDepth),
              m: config.threshold,
            ),
          ),
        );
        continue;
      }

      final script = Script.fromRaw(byteData: psbt.getOutputScript(i));
      outputs.add(
        sdk.TrezorTxOutput(
          address: script.toAddress(),
          amount: psbt.getOutputAmount(i),
          scriptType: "PAYTOADDRESS",
        ),
      );
    }

    final signed = await _trezorBitcoin.signTransaction(
      inputs: inputs,
      outputs: outputs,
      prevTxs: prevTxs,
      version: psbt.getGlobalTxVersion(),
      lockTime: psbt.getGlobalFallbackLocktime() ?? 0,
    );

    for (var i = 0; i < inputCount; i++) {
      psbt.setInputPartialSig(
        i,
        ownPubkeys[i],
        Uint8List.fromList([...signed.signatures[i], BitcoinOpCodeConst.SIGHASH_ALL]),
      );
    }

    return psbt;
  }
}
