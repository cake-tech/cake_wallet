import "package:cake_wallet/utils/token_utilities.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/tron_token.dart";

class SwapCurrencyStore {
  SwapCurrencyStore()
    : depositCurrencies = CryptoCurrency.all
          .where((cryptoCurrency) => !excludeDepositCurrencies.contains(cryptoCurrency))
          .toList(),
      receiveCurrencies = CryptoCurrency.all
          .where((cryptoCurrency) => !excludeReceiveCurrencies.contains(cryptoCurrency))
          .toList() {
    _injectUserEthTokensIntoCurrencyLists();
  }

  static const excludeDepositCurrencies = [
    CryptoCurrency.btt,
    CryptoCurrency.usdtOmni,
    CryptoCurrency.avaxc,
  ];
  static const excludeReceiveCurrencies = [
    CryptoCurrency.btt,
    CryptoCurrency.usdtOmni,
    CryptoCurrency.avaxc,
  ];

  final List<CryptoCurrency> receiveCurrencies;
  final List<CryptoCurrency> depositCurrencies;

  static final _currencies = CryptoCurrency.all.toSet();

  static final _defaultTokens = {
    for (final token in TokenUtilities.loadDefaultEvmTokensForSwap())
      (token.network, token.contractAddress.toLowerCase()): token.title,
    for (final token in TokenUtilities.loadDefaultSolTokensForSwap())
      (token.network, token.mintAddress): token.title,
    for (final token in TokenUtilities.loadDefaultTronTokensForSwap())
      (token.network, token.contractAddress): token.title,
  };

  static String? assetGroup(CryptoCurrency currency) {
    if (currency.isPotentialScam) {
      return null;
    }
    final address = switch (currency) {
      Erc20Token() => currency.contractAddress.toLowerCase(),
      SPLToken() => currency.mintAddress,
      TronToken() => currency.contractAddress,
      _ => null,
    };
    if (address != null) {
      return _defaultTokens[(currency.network, address)];
    }
    return _currencies.contains(currency) ? currency.title.toUpperCase() : null;
  }

  Future<void> _injectUserEthTokensIntoCurrencyLists() async {
    final tokens = [
      ...await TokenUtilities.loadEvmTokensForSwap(),
      ...await TokenUtilities.loadSolTokensForSwap(),
      ...await TokenUtilities.loadTronTokensForSwap(),
    ];
    final toAddReceive = <CryptoCurrency>[];
    final toAddDeposit = <CryptoCurrency>[];

    for (final token in tokens) {
      if (!_listContainsToken(receiveCurrencies, token)) {
        toAddReceive.add(token);
      }
      if (!_listContainsToken(depositCurrencies, token)) {
        toAddDeposit.add(token);
      }
    }

    if (toAddReceive.isNotEmpty) {
      receiveCurrencies.addAll(toAddReceive);
    }
    if (toAddDeposit.isNotEmpty) {
      depositCurrencies.addAll(toAddDeposit);
    }
  }

  bool _listContainsToken(List<CryptoCurrency> list, CryptoCurrency token) => list.any((item) {
    if (item is Erc20Token && token is Erc20Token) {
      return item.contractAddress.toLowerCase() == token.contractAddress.toLowerCase();
    }
    if (item is SPLToken && token is SPLToken) {
      return item.mintAddress.toLowerCase() == token.mintAddress.toLowerCase();
    }
    if (item is TronToken && token is TronToken) {
      return item.contractAddress.toLowerCase() == token.contractAddress.toLowerCase();
    }
    return item.title.toUpperCase() == token.symbol.toUpperCase() &&
        (item.tag?.toUpperCase() == token.tag?.toUpperCase() || item.tag == null);
  });
}
