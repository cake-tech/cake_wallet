import "dart:async";
import "dart:convert";
import "dart:developer";
import "dart:typed_data";

import "package:bitbox_flutter/bitbox_flutter.dart";
import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/hardware/bitcoin_hardware_wallet_service.dart";
import "package:cw_bitcoin/multisig/multisig_config.dart";
import "package:cw_bitcoin/psbt/transaction_builder.dart";
import "package:cw_bitcoin/psbt/v0_deserialize.dart";
import "package:cw_bitcoin/psbt/v0_finalizer.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/hardware/hardware_account_data.dart";
import "package:cw_core/hardware/hardware_wallet_service.dart";
import "package:cw_core/multisig/multisig_config.dart";
import "package:cw_core/wallet_info.dart";
import "package:ledger_bitcoin/psbt.dart";
import "package:ledger_bitcoin/src/psbt/constants.dart";

class BitcoinBitboxService extends HardwareWalletService with BitcoinHardwareWalletService {
  BitcoinBitboxService(this.manager);

  // https://github.com/BitBoxSwiss/bitbox02-api-go/blob/ae070b1d41bf1cf00588fa6f498b4734b5ecd6fc/api/firmware/messages/btc.pb.go#L252
  static const keyType = 1; // xPUB

  // https://github.com/BitBoxSwiss/bitbox02-api-go/blob/ae070b1d41bf1cf00588fa6f498b4734b5ecd6fc/api/firmware/messages/btc.pb.go#L40
  static const int bitboxCoinType = 0;

  final BitboxConnection manager;

  BitboxBitcoin _getBitcoin() => BitboxBitcoin(manager.ffi, coinType: bitboxCoinType);

  @override
  Future<List<BitcoinHardwareAccountData>> getAvailableAccounts(
      {int index = 0, int limit = 5}) async {
    final accounts = <BitcoinHardwareAccountData>[];
    final indexRange = List.generate(limit, (i) => i + index);

    final fingerprint = await getMasterFingerprint();

    for (final i in indexRange) {
      final derivationPath = "m/84'/0'/$i'";
      final xPub = await _getBitcoin().getXPub(derivationPath, addressType: keyType);
      final hd = Bip32Slip10Secp256k1.fromExtendedKey(xPub).childKey(Bip32KeyIndex(0));
      final address = generateP2WPKHAddress(hd: hd, index: 0, network: BitcoinNetwork.mainnet);

      accounts.add(
        BitcoinHardwareAccountData(
          address: address,
          accountIndex: i,
          derivationPath: derivationPath,
          xpub: xPub,
          masterFingerprint: fingerprint,
        ),
      );
    }

    return accounts;
  }

  @override
  Future<MultisigSigner> getMultisigSigner({int account = 0}) async {
    final derivationPath = "m/48'/0'/$account'/2'";

    final fingerprint = await getMasterFingerprint();
    final xPub = await _getBitcoin().getXPub(derivationPath, addressType: keyType);
    final hd = Bip32Slip10Secp256k1.fromExtendedKey(xPub).childKey(Bip32KeyIndex(0));
    final address = generateP2WPKHAddress(hd: hd, index: 0, network: BitcoinNetwork.mainnet);

    return BitcoinMultisigSigner(
      xPub: xPub,
      masterFingerprint: hex.encode(fingerprint),
      derivationPath: derivationPath,
      name: address,
      hardwareWalletType: HardwareWalletType.bitbox,
    );
  }

  @override
  Future<Uint8List> signTransaction({required String transaction}) async {
    final psbt = PsbtV2()..deserialize(base64Decode(transaction));
    log(base64Encode(psbt.asPsbtV0()), name: "PSBT");
    final signedPsbt = await _getBitcoin().signPsbt(base64Encode(psbt.asPsbtV0()));
    log(signedPsbt, name: "signed PSBT");
    final transactionRes = PsbtV2()
      ..deserializeV0(base64Decode(signedPsbt))
      ..finalizeV0();
    return transactionRes.extract();
  }

  @override
  Future<Uint8List> signMessage({required Uint8List message, String? derivationPath}) =>
      _getBitcoin().signMessage(derivationPath ?? "m/84'/0'/0'/0/0", message);

  @override
  Future<Uint8List> getMasterFingerprint() => _getBitcoin().getMasterFingerprint();

  @override
  Future<String?> registerWalletPolicy(BitcoinMultisigConfig config, String walletName) async {
    final fingerprint = hex.encode(await getMasterFingerprint());
    final policy = BitboxMultisigConfig(
      threshold: config.threshold,
      xpubs: config.signers.map((s) => s.xPub).toList(),
      ourXpubIndex: config.signers.indexWhere((s) => s.masterFingerprint == fingerprint),
    );

    await _getBitcoin().registerPolicy(policy, "m/48'/0'/0'/2'", walletName);
    return "";
  }

  @override
  Future<PsbtV2> signMultisigTransaction(
    PsbtV2 psbt,
    BitcoinMultisigConfig config,
    String masterFingerprint,
  ) async {
    final signerIndex = config.signers.indexWhere((s) => s.masterFingerprint == masterFingerprint);
    final policy = BitboxMultisigConfig(
      threshold: config.threshold,
      xpubs: config.signers.map((s) => s.xPub).toList(),
      ourXpubIndex: signerIndex,
    );

    final psbtCopy = PsbtV2();
    psbt.copy(psbtCopy);
    final signedPsbt = await _getBitcoin().signPsbtWithPolicy(
      base64Encode(psbtCopy.asPsbtV0()),
      policy,
      config.signers[signerIndex].derivationPath,
    );
    final signed = PsbtV2()..deserializeV0(base64Decode(signedPsbt));

    // bitbox02-api-go replaces each input's PartialSigs with only its own, dropping
    // cosigner signatures, so merge the BitBox signatures into the original PSBT.
    for (var i = 0; i < psbt.getGlobalInputCount(); i++) {
      for (final pubkey in signed.getInputKeyDatas(i, PSBTIn.partialSig)) {
        psbt.setInputPartialSig(i, pubkey, signed.getInputPartialSig(i, pubkey)!);
      }
    }
    return psbt;
  }
}

class LitecoinBitboxService extends HardwareWalletService
    with BitcoinHardwareWalletService, LitecoinHardwareWalletService {
  LitecoinBitboxService(this.manager);

  final BitboxConnection manager;

  // https://github.com/BitBoxSwiss/bitbox02-api-go/blob/ae070b1d41bf1cf00588fa6f498b4734b5ecd6fc/api/firmware/messages/btc.pb.go#L40
  static const int bitboxCoinType = 2;

  BitboxBitcoin _getBitcoin() => BitboxBitcoin(manager.ffi, coinType: bitboxCoinType);

  @override
  Future<List<HardwareAccountData>> getAvailableAccounts({int index = 0, int limit = 5}) async {
    final accounts = <HardwareAccountData>[];
    final indexRange = List.generate(limit, (i) => i + index);

    // https://github.com/BitBoxSwiss/bitbox02-api-go/blob/ae070b1d41bf1cf00588fa6f498b4734b5ecd6fc/api/firmware/messages/btc.pb.go#L252
    const keyType = 1; // xPUB
    for (final i in indexRange) {
      final derivationPath = "m/84'/2'/$i'";
      final xPub = await _getBitcoin().getXPub(derivationPath, addressType: keyType);
      final hd = Bip32Slip10Secp256k1.fromExtendedKey(xPub).childKey(Bip32KeyIndex(0));
      final address = generateP2WPKHAddress(hd: hd, index: 0, network: LitecoinNetwork.mainnet);

      accounts.add(
        HardwareAccountData(
          address: address,
          accountIndex: i,
          derivationPath: derivationPath,
          xpub: xPub,
        ),
      );
    }

    return accounts;
  }

  @override
  Future<Uint8List> signMessage({required Uint8List message, String? derivationPath}) =>
      _getBitcoin().signMessage(derivationPath ?? "m/84'/0'/0'/0/0", message);

  @override
  Future<String> signLitecoinTransaction({
    required List<PSBTReadyBitcoinOutput> outputs,
    required List<PSBTReadyUtxoWithAddress> inputs,
    required Map<String, PublicKeyWithDerivationPath> publicKeys,
  }) async {
    final psbt = PSBTTransactionBuild(inputs: inputs, outputs: outputs).psbt;

    final signedPsbt = await _getBitcoin().signPsbt(base64Encode(psbt.asPsbtV0()));
    final transactionRes = PsbtV2()
      ..deserializeV0(base64Decode(signedPsbt))
      ..finalizeV0();

    return hex.encode(transactionRes.extract());
  }

  @override
  Future<Uint8List> getMasterFingerprint() => _getBitcoin().getMasterFingerprint();

  @override
  Future<String?> registerWalletPolicy(BitcoinMultisigConfig config, String walletName) =>
      throw UnimplementedError();

  @override
  Future<PsbtV2> signMultisigTransaction(
    PsbtV2 psbt,
    BitcoinMultisigConfig config,
    String masterFingerprint,
  ) =>
      throw UnimplementedError();
}
