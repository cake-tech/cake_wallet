import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";

// basically anything less than 0.00001 for native and 0.01 for stablecoins
// we can always ajust based on feedback from support
bool isNativeDust(Money amount) =>
    amount < Money.parse("0.00001", amount.currency, strictParsing: false);

bool isStablecoinDust(String symbol, Money amount) =>
    CryptoCurrency.isStablecoinSymbol(symbol) &&
    amount < Money.parse("0.01", amount.currency, strictParsing: false);
