import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_bitcoin/multisig/multisig_config.dart';

/// Derives BIP-67 sorted k-of-n P2WSH multisig addresses from the cosigner
/// account xpubs. Child paths are non-hardened (branch 0 = receive,
/// branch 1 = change; then the address index), so everything works from
/// public keys only — the wallet never needs a private key.
class MultisigAddressDerivation {
  MultisigAddressDerivation({required this.config, required this.network})
      : _accountNodes =
            config.signers.map((c) => Bip32Slip10Secp256k1.fromExtendedKey(c.xPub)).toList();

  final BitcoinMultisigConfig config;
  final BasedUtxoNetwork network;
  final List<Bip32Slip10Secp256k1> _accountNodes;

  /// Compressed pubkeys (lowercase hex) of every cosigner at branch/index,
  /// sorted lexicographically per BIP-67 to match sortedmulti() semantics.
  List<String> sortedPublicKeysAt(int branch, int index) => _accountNodes
      .map(
        (node) => ECPublic.fromBip32(
          node.childKey(Bip32KeyIndex(branch)).childKey(Bip32KeyIndex(index)).publicKey,
        ).toHex().toLowerCase(),
      )
      .toList()
    ..sort();

  /// Unsorted pubkeys in cosigner (descriptor) order — needed to attribute a
  /// PSBT bip32Derivation entry back to the cosigner that owns it.
  List<String> publicKeysInCosignerOrderAt(int branch, int index) => _accountNodes
      .map(
        (node) => ECPublic.fromBip32(
          node.childKey(Bip32KeyIndex(branch)).childKey(Bip32KeyIndex(index)).publicKey,
        ).toHex().toLowerCase(),
      )
      .toList();

  MultiSignatureAddress multisigAt(int branch, int index) => MultiSignatureAddress(
        threshold: config.threshold,
        signers: sortedPublicKeysAt(branch, index)
            .map((k) => MultiSignatureSigner(publicKey: k, weight: 1))
            .toList(),
      );

  String addressAt(int branch, int index) =>
      // NOTE: MultiSignatureAddress.toP2wshAddress is broken in the cake fork of
      // bitcoin_base (it passes the witness script to P2wshAddress.fromScriptPubkey)
      //
      // build the P2WSH address from the redeem script directly.
      P2wshAddress.fromRedeemScript(script: multisigAt(branch, index).multiSigScript)
          .toAddress(network);
}
