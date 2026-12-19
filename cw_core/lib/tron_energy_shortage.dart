import "package:cw_core/amount/money.dart";

class TronEnergyShortage {
  const TronEnergyShortage({
    required this.requiredEnergy,
    required this.missingEnergy,
    required this.normalFee,
    required this.networkFeeWhenRenting,
  });

  final int requiredEnergy;
  final int missingEnergy;

  final Money normalFee;
  final Money networkFeeWhenRenting;
}
