import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/electrum.dart';
import 'package:cw_bitcoin/exceptions.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/multisig/multisig_config.dart';
import 'package:cw_core/pending_transaction.dart';

class PendingBitcoinMultiSigTransaction extends PendingMultisigTransaction {
  PendingBitcoinMultiSigTransaction({
    required this.hasChange,
    required this.multisigConfig,
    required this.amount,
    required this.fee,
    required this.electrumClient,
    this.network,
    this.isSendAll = false,
  });

  final ElectrumClient electrumClient;
  final BasedUtxoNetwork? network;
  final bool isSendAll;
  final bool hasChange;

  @override
  final MultisigConfig multisigConfig;

  @override
  final Money amount;

  @override
  final Money fee;

  @override
  String get amountFormatted => amount.toString();

  @override
  Future<void> commit() async {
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
          } else if (!isSendAll) {
            throw BitcoinTransactionCommitFailedDustOutput();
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
  // TODO: implement hex
  String get hex => throw UnimplementedError();

  @override
  // TODO: implement id
  String get id => throw UnimplementedError();

  @override
  // TODO: implement signedSigners
  List<MultisigSigner> get signedSigners => throw UnimplementedError();

  @override
  Future<void> signWithSigner(MultisigSigner signer) {
    throw UnimplementedError();
  }
}
