import "package:cw_core/transaction_info.dart";

extension PayjoinTransactionInfo on TransactionInfo {
  // Only a saved session proves a payjoin; "isDetectedPayjoin" is a guess from mixed inputs.
  bool get isConfirmedPayjoin =>
      additionalInfo["isOurSentPayjoin"] == true || additionalInfo["isOurReceivedPayjoin"] == true;
}
