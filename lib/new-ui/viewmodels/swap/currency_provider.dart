import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/utils/token_utilities.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/tron_token.dart";

class SwapCurrencyStore {
  SwapCurrencyStore()
    : depositCurrencies = [...CryptoCurrency.all, ..._addedNetworkNatives]
          .where((cryptoCurrency) => !excludeDepositCurrencies.contains(cryptoCurrency))
          .toList(),
      receiveCurrencies = [...CryptoCurrency.all, ..._addedNetworkNatives]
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

  static List<CryptoCurrency> get _addedNetworkNatives =>
      [for (final chain in evm?.getAddedChains() ?? const <ChainInfo>[]) chain.currency];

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

  // A token on an added network is only ever a duplicate of the same contract on its own chain
  bool _listContainsToken(List<CryptoCurrency> list, CryptoCurrency token) => list.any((item) {
    if (item is Erc20Token && token is Erc20Token) {
      return item.contractAddress.toLowerCase() == token.contractAddress.toLowerCase() &&
          (!EvmNativeCurrencies.isAddedNetworkCurrency(token) || item.chainId == token.chainId);
    }
    if (EvmNativeCurrencies.isAddedNetworkCurrency(token)) {
      return false;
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
