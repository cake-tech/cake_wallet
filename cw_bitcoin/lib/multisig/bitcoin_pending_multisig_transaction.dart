import 'dart:typed_data';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/utils/binary/utils.dart';
import 'package:cw_bitcoin/electrum.dart';
import 'package:cw_bitcoin/exceptions.dart';
import 'package:cw_bitcoin/hardware/bitcoin_hardware_wallet_service.dart';
import 'package:cw_bitcoin/hardware/bitcoin_ledger_service.dart';
import 'package:cw_bitcoin/multisig/multisig_config.dart';
import 'package:cw_bitcoin/multisig/multisig_wallet.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/hardware/hardware_wallet_service.dart';
import 'package:cw_core/multisig/multisig_config.dart';
import 'package:cw_core/pending_transaction.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:ledger_bitcoin/ledger_bitcoin.dart';
import 'package:ledger_bitcoin/psbt.dart';
import 'package:ledger_bitcoin/src/psbt/constants.dart';

class PendingBitcoinMultiSigTransaction extends PendingMultisigTransaction {
  PendingBitcoinMultiSigTransaction({
    required this.psbt,
    required this.wallet,
    required this.hasChange,
    required this.multisigConfig,
    required this.amount,
    required this.fee,
    required this.electrumClient,
    this.network,
  });

  final ElectrumClient electrumClient;
  final BitcoinMultisigWallet wallet;
  final BasedUtxoNetwork? network;
  final bool hasChange;
  PsbtV2 psbt;
  List<BitcoinMultisigSigner> _signedSigners = [];

  @override
  final BitcoinMultisigConfig multisigConfig;

  @override
  final Money amount;

  @override
  final Money fee;

  @override
  String get amountFormatted => amount.toString();

  @override
  Future<void> commit() async {
    // finalize() clears the partial sigs, so only run it once in case commit is retried.
    if (_finalHex == null) {
      psbt.finalize();
      _finalHex = BytesUtils.toHexString(psbt.extract());
    }
    int? callId;

    final result = await electrumClient.broadcastTransaction(
      transactionRaw: hex,
      network: network,
      idCallback: (id) => callId = id,
    );

    if (result.isEmpty) {
      if (callId != null) {
        final error = electrumClient.getErrorMessage(callId!);

        if (error.contains("dust")) {
          if (hasChange) {
            throw BitcoinTransactionCommitFailedDustChange();
          } else {
            throw BitcoinTransactionCommitFailedDustOutputSendAll();
          }
        }

        if (error.contains("bad-txns-vout-negative")) {
          throw BitcoinTransactionCommitFailedVoutNegative();
        }

        if (error.contains("non-BIP68-final")) {
          throw BitcoinTransactionCommitFailedBIP68Final();
        }

        if (error.contains("min fee not met")) {
          throw BitcoinTransactionCommitFailedLessThanMin();
        }

        throw BitcoinTransactionCommitFailed(errorMessage: error);
      }

      throw BitcoinTransactionCommitFailed();
    }
  }

  @override
  Future<Map<String, String>> commitUR() => throw UnimplementedError();

  @override
  String get hex => _finalHex ?? "";

  String? _finalHex;

  @override
  String get id => BtcTransaction.fromRaw(BytesUtils.toHexString(psbt.extractUnsignedTX(false)))
      .txId(); // BtcTransaction.fromRaw(hex).txId();

  @override
  List<MultisigSigner> get signedSigners => _signedSigners;

  @override
  Future<void> signWithSigner(MultisigSigner signer, HardwareWalletService service) async {
    if (signer is BitcoinMultisigSigner && service is BitcoinHardwareWalletService) {
      if (_signedSigners.any((s) => s.keyOrigin == signer.keyOrigin)) {
        printV("Ya sneaky fuck!");
        return;
      }
      
      final masterFingerprint =
          await (service as BitcoinHardwareWalletService).getMasterFingerprint();
      if (signer.masterFingerprint != BytesUtils.toHexString(masterFingerprint)) {
        throw ArgumentError("Fingerprint missmatch with the PSBT");
      }

      if (signer.walletHmac == null) {
        signer.walletHmac = await (service as BitcoinHardwareWalletService).registerWalletPolicy(
          multisigConfig,
          wallet.name,
        );
        await wallet.saveUpdatedSigner(signer);
      }

      if (service case final BitcoinLedgerService ledgerService) {
        final policy = WalletPolicy(
          wallet.name,
          multisigConfig.toPolicy(),
          multisigConfig.signers.map((c) => c.keyOrigin).toList(),
        );

         psbt = await ledgerService.bitcoinLedgerApp.signMultisigPsbt(psbt: psbt, walletPolicy: policy, walletHMAC: Uint8List.fromList(BytesUtils.fromHexString(signer.walletHmac!)));
      } else {
        psbt = await (service as BitcoinHardwareWalletService).signMultisigTransaction(psbt, multisigConfig, BytesUtils.toHexString(masterFingerprint));
      }

      // Devices silently skip inputs they don't recognise as their own, and the
      // finalizer only accepts signatures for pubkeys in the witness script, so
      // make sure every input carries a signature for this signer's own key.
      for (var i = 0; i < psbt.getGlobalInputCount(); i++) {
        final ownPubkeys = _pubkeysForFingerprint(i, signer.masterFingerprint);
        final sigPubkeys =
            psbt.getInputKeyDatas(i, PSBTIn.partialSig).map(BytesUtils.toHexString).toList();
        if (!ownPubkeys.any(sigPubkeys.contains)) {
          throw Exception("Signer ${signer.name} (${signer.masterFingerprint}) did not sign "
              "input $i with its key ${ownPubkeys.join(", ")}; "
              "signatures present for: ${sigPubkeys.join(", ")}");
        }
      }

      _signedSigners.add(signer);
    }
  }

  /// Pubkeys of [inputIndex] whose BIP32 derivation belongs to [fingerprint].
  List<String> _pubkeysForFingerprint(int inputIndex, String fingerprint) => psbt
      .getInputKeyDatas(inputIndex, PSBTIn.bip32Derivation)
      .where((pubkey) =>
          BytesUtils.toHexString(psbt.getInputBip32Derivation(inputIndex, pubkey)!.$1) ==
          fingerprint.toLowerCase())
      .map(BytesUtils.toHexString)
      .toList();
}
