import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";

class EnergyRental {
  const EnergyRental({
    required this.orderId,
    required this.paymentId,
    required this.price,
    required this.requiredEnergy,
    required this.paidAt,
    required this.recipient,
    required this.amount,
    required this.tokenContract,
  });

  factory EnergyRental.fromJson(Map<String, dynamic> json) => EnergyRental(
    orderId: json["orderId"] as String,
    paymentId: json["paymentId"] as String,
    price: Money.parse(json["price"] as String, CryptoCurrency.trx),
    requiredEnergy: json["requiredEnergy"] as int,
    paidAt: DateTime.fromMillisecondsSinceEpoch(json["paidAt"] as int),
    recipient: json["recipient"] as String,
    amount: json["amount"] as String,
    tokenContract: json["tokenContract"] as String,
  );

  static const _duration = Duration(hours: 1);
  static const _usualDelivery = Duration(minutes: 2);
  static const _usualConfirmation = Duration(minutes: 1);

  final String orderId;
  final String paymentId;
  final Money price;
  final int requiredEnergy;
  final DateTime paidAt;

  final String recipient;
  final String amount;
  final String tokenContract;

  DateTime get endsAt => paidAt.add(_duration);

  bool get hasEnded => DateTime.now().isAfter(endsAt);

  bool get isLate => DateTime.now().isAfter(paidAt.add(_usualDelivery));

  bool get canPaymentStillConfirm => DateTime.now().isBefore(paidAt.add(_usualConfirmation));

  EnergyRental copyWith({
    int? requiredEnergy,
    String? recipient,
    String? amount,
    String? tokenContract,
  }) => EnergyRental(
    orderId: orderId,
    paymentId: paymentId,
    price: price,
    paidAt: paidAt,
    requiredEnergy: requiredEnergy ?? this.requiredEnergy,
    recipient: recipient ?? this.recipient,
    amount: amount ?? this.amount,
    tokenContract: tokenContract ?? this.tokenContract,
  );

  Map<String, dynamic> toJson() => {
    "orderId": orderId,
    "paymentId": paymentId,
    "price": price.toString(),
    "requiredEnergy": requiredEnergy,
    "paidAt": paidAt.millisecondsSinceEpoch,
    "recipient": recipient,
    "amount": amount,
    "tokenContract": tokenContract,
  };
}
