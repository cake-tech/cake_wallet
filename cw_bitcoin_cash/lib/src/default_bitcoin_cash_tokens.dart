import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/currency_groups.dart";

class DefaultBitcoinCashTokens {
  final List<BitcoinCashToken> _defaultTokens = [
    BitcoinCashToken(
      name: "Moria USD",
      symbol: "MUSD",
      category: "905c7a59452f4d2bad9a5d4938dd1c3e08aa77148b34d42ec5d5b7e419216e70",
      decimal: 6,
      groups: {CurrencyGroups.stablecoin},
    ),
    BitcoinCashToken(
      name: "ParyonUSD",
      symbol: "PUSD",
      category: "2469acc5afa4b10cb5b5c04afb89c3a3ffd61c5da9c01e26d00951cae2a02544",
      decimal: 2,
      groups: {CurrencyGroups.stablecoin},
    ),
  ];

  List<BitcoinCashToken> get initialTokens => _defaultTokens;
}
