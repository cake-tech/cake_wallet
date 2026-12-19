import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";

enum EnergyOrderStatus {
  provisioning("provisioning"),
  awaitingPayment("awaiting_payment"),
  processing("processing"),
  completed("completed"),
  expired("expired"),
  underpaid("underpaid"),
  requiresReview("requires_review");

  const EnergyOrderStatus(this.value);

  factory EnergyOrderStatus.fromValue(String value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => EnergyOrderStatus.processing,
  );

  final String value;

  bool get isUnpaid => this == provisioning || this == awaitingPayment || this == expired;

  bool get needsSupport => this == expired || this == underpaid || this == requiresReview;
}

class EnergyOrder {
  const EnergyOrder({
    required this.id,
    required this.paymentAddress,
    required this.price,
    required this.payBefore,
  });

  factory EnergyOrder.fromJson(Map<String, dynamic> json) {
    final payment = json["payment"] as Map<String, dynamic>;

    final secondsToPay = (payment["remainingSeconds"] as num).toInt() - _paymentMargin.inSeconds;

    return EnergyOrder(
      id: json["orderId"] as String,
      paymentAddress: payment["address"] as String,
      price: Money.parse(payment["amountDue"].toString(), CryptoCurrency.trx),
      payBefore: DateTime.now().add(Duration(seconds: secondsToPay)),
    );
  }

  static const _paymentMargin = Duration(minutes: 2);

  final String id;
  final String paymentAddress;
  final Money price;
  final DateTime payBefore;

  bool get canStillBePaid => DateTime.now().isBefore(payBefore);
}
