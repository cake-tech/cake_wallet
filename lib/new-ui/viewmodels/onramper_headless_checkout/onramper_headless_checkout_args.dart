import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cw_core/crypto_currency.dart";
import "package:onramper_flutter/onramper_flutter.dart";

class OnramperHeadlessCheckoutArgs {
  const OnramperHeadlessCheckoutArgs({
    required this.fiat,
    required this.curr,
    required this.fiatAmount,
    required this.quotedRate,
    required this.destinationId,
    required this.network,
    required this.walletAddress,
    required this.paymentMethod,
    required this.buttonStyle,
    this.rampId,
  });

  final FiatCurrency fiat;
  final CryptoCurrency curr;
  final double fiatAmount;

  final double quotedRate;

  final String destinationId;

  final String network;
  final String walletAddress;

  final String paymentMethod;
  final CheckoutButtonStyle buttonStyle;

  final String? rampId;

  CheckoutIntentRequest toCheckoutIntentRequest() => CheckoutIntentRequest(
    transactionData: OnramperTransactionData(
      source: fiat.name.toLowerCase(),
      destination: destinationId,
      amount: fiatAmount,
      type: TransactionType.buy,
      paymentMethod: paymentMethod,
      wallet: WalletInfo(network: network, address: walletAddress),
    ),
    onlyOnramps: rampId == null ? null : [rampId!],
  );
}
