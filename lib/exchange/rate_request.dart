import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";

sealed class RateRequest {
  const RateRequest({
    this.isExternalSend = false,
    this.refundAddress,
    this.isSwapAll = false,
    this.confidentialMode = ConfidentialMode.standard,
  });

  final bool isExternalSend;
  final String? refundAddress;
  final bool isSwapAll;
  final ConfidentialMode confidentialMode;

  CryptoCurrency get depositCurrency;

  CryptoCurrency get payoutCurrency;

  Money get amount;

  bool isSameQuery(RateRequest other) =>
      (this is FixedRateRequest) == (other is FixedRateRequest) &&
      depositCurrency == other.depositCurrency &&
      payoutCurrency == other.payoutCurrency &&
      isExternalSend == other.isExternalSend &&
      refundAddress == other.refundAddress &&
      isSwapAll == other.isSwapAll &&
      confidentialMode == other.confidentialMode;

  @override
  bool operator ==(Object other) =>
      other is RateRequest && isSameQuery(other) && amount == other.amount;

  @override
  int get hashCode => Object.hash(
      this is FixedRateRequest,
      depositCurrency,
      payoutCurrency,
      amount,
      isExternalSend,
      refundAddress,
      isSwapAll,
      confidentialMode,
    );

  Map<String, dynamic> toJson() => {
    "depositCurrency": depositCurrency.serialized,
    "payoutCurrency": payoutCurrency.serialized,
    "amount": amount.serialized,
    "isFixedRate": this is FixedRateRequest,
    "isExternalSend": isExternalSend,
    "refundAddress": ?refundAddress,
    "isSwapAll": isSwapAll,
    if (confidentialMode != ConfidentialMode.standard) "confidentialMode": confidentialMode.name,
  };
}

final class FloatingRateRequest extends RateRequest {
  const FloatingRateRequest({
    required this.depositAmount,
    required this.payoutCurrency,
    bool isExternalSend = false,
    String? refundAddress,
    bool isSwapAll = false,
    ConfidentialMode confidentialMode = ConfidentialMode.standard,
  }) : super(
          isExternalSend: isExternalSend,
          refundAddress: refundAddress,
          isSwapAll: isSwapAll,
          confidentialMode: confidentialMode,
        );

  final Money depositAmount;

  @override
  final CryptoCurrency payoutCurrency;

  @override
  CryptoCurrency get depositCurrency => depositAmount.currency as CryptoCurrency;

  @override
  Money get amount => depositAmount;
}

final class FixedRateRequest extends RateRequest {
  const FixedRateRequest({
    required this.depositCurrency,
    required this.payoutAmount,
    bool isExternalSend = false,
    String? refundAddress,
    bool isSwapAll = false,
    ConfidentialMode confidentialMode = ConfidentialMode.standard,
  }) : super(
          isExternalSend: isExternalSend,
          refundAddress: refundAddress,
          isSwapAll: isSwapAll,
          confidentialMode: confidentialMode,
        );

  @override
  final CryptoCurrency depositCurrency;

  final Money payoutAmount;

  @override
  CryptoCurrency get payoutCurrency => payoutAmount.currency as CryptoCurrency;

  @override
  Money get amount => payoutAmount;
}
