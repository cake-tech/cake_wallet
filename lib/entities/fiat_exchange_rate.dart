import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/currency.dart";

ExchangeRate fiatExchangeRate(Currency base, double price, Currency fiat) {
  final safePrice = price.isFinite && price > 0 ? price : 0.0;
  final priceString = safePrice.toString().contains("e")
      ? safePrice.toStringAsFixed(20)
      : safePrice.toString();

  return ExchangeRate.fromAmounts(
    Money.parse("1", base),
    Money.parse(priceString, fiat, strictParsing: false),
  );
}
