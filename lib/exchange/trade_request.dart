import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";

class TradeRequest {
  TradeRequest({
    required this.refundAddress,
    required this.payoutAddress,
    required this.depositAmount,
    required this.payoutAmount,
    required this.isFixedRate,
    this.isExternalSend = false,
    this.isSwapAll = false,
    this.confidentialMode = ConfidentialMode.standard,
    this.refundInvoice,
    this.payoutInvoice,
    String? toAddressExtraId,
    // providers really don't like when you send an empty extraId, so we make it null
  }) : toAddressExtraId = toAddressExtraId?.isEmpty ?? false ? null : toAddressExtraId;

  final String refundAddress;
  final String payoutAddress;
  // set when the address is a lightning address, for providers that can't take those
  final String? refundInvoice;
  final String? payoutInvoice;
  final Money depositAmount;
  final Money payoutAmount;
  final String? toAddressExtraId;
  final bool isFixedRate;
  final bool isExternalSend;
  final bool isSwapAll;
  final ConfidentialMode confidentialMode;

  CryptoCurrency get depositCurrency => depositAmount.currency as CryptoCurrency;

  CryptoCurrency get payoutCurrency => payoutAmount.currency as CryptoCurrency;

  RateRequest get rateRequest => isFixedRate
      ? FixedRateRequest(
          depositCurrency: depositCurrency,
          payoutAmount: payoutAmount,
          isExternalSend: isExternalSend,
          refundAddress: isExternalSend ? refundAddress : null,
          isSwapAll: isSwapAll,
          confidentialMode: confidentialMode,
        )
      : FloatingRateRequest(
          depositAmount: depositAmount,
          payoutCurrency: payoutCurrency,
          isExternalSend: isExternalSend,
          refundAddress: isExternalSend ? refundAddress : null,
          isSwapAll: isSwapAll,
          confidentialMode: confidentialMode,
        );

  Map<String, dynamic> toJson() => {
      "refundAddress": refundAddress,
      "payoutAddress": payoutAddress,
      "refundInvoice": refundInvoice,
      "payoutInvoice": payoutInvoice,
      "depositAmount": depositAmount.serialized,
      "payoutAmount": payoutAmount.serialized,
      "toAddressExtraId": toAddressExtraId,
      "isFixedRate": isFixedRate,
      "isExternalSend": isExternalSend,
      "isSwapAll": isSwapAll,
      if (confidentialMode != ConfidentialMode.standard) "confidentialMode": confidentialMode.name,
    };
}
