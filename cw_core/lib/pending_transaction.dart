import 'package:cw_core/amount/money.dart';
import 'package:cw_core/hardware/hardware_wallet_service.dart';
import 'package:cw_core/multisig/multisig_config.dart';

class PendingChange {
  PendingChange(this.address, this.amount);

  final String address;
  final BigInt amount;
}

mixin PendingTransaction {
  String get id;

  Money get amount;

  Money get fee;

  Money? get additionalCost => null;

  String get amountFormatted;

  String get feeFormatted => fee.toStringWithSymbol(fractionalDigits: 8);

  String get feeFormattedValue => fee.toStringWithPrecision(fractionalDigits: 8);
  String? feeRate;

  String get hex;

  String? get evmTxHashFromRawHex => null;

  int? get outputCount => null;
  PendingChange? change;

  bool shouldCommitUR() => false;

  Future<void> commit();

  Future<Map<String, String>> commitUR();
}

abstract class PendingMultisigTransaction with PendingTransaction {
  MultisigConfig get multisigConfig;

  List<MultisigSigner> get signedSigners;

  Future<void> signWithSigner(MultisigSigner signer, HardwareWalletService service) =>
      throw UnimplementedError();
}
