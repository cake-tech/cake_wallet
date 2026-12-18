import 'package:cw_core/amount/money.dart';
import "package:cw_core/tron_energy_shortage.dart";

class PendingChange {
  final String address;
  final BigInt amount;

  PendingChange(this.address, this.amount);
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
  TronEnergyShortage? get tronEnergyShortage => null;
  int? get outputCount => null;
  PendingChange? change;

  bool shouldCommitUR() => false;

  Future<void> commit();
  Future<Map<String, String>> commitUR();
}
