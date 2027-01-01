import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_api_schema.dart";
import "package:cake_wallet/utils/token_utilities.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/tron_token.dart";

class PegarouteAsset {
  const PegarouteAsset({required this.chain, required this.token, required this.isNative});

  final String chain;
  final String token;
  final bool isNative;
}

class PegarouteCurrencyMapper {
  const PegarouteCurrencyMapper();

  static const _chainAliases = <String, String>{
    "ETH": "ETH",
    "ETHEREUM": "ETH",
    "BSC": "BSC",
    "BNB": "BSC",
    "BASE": "BASE",
    "ARB": "ARBITRUM",
    "ARBITRUM": "ARBITRUM",
    "POL": "POLYGON",
    "POLYGON": "POLYGON",
    "MATIC": "POLYGON",
    "ROB": "ROBINHOOD",
    "ROBINHOOD": "ROBINHOOD",
    "AVAXC": "AVAX",
    "AVAX": "AVAX",
    "AVALANCHE": "AVAX",
    "TRX": "TRON",
    "TRON": "TRON",
    "SOL": "SOL",
    "SOLANA": "SOL",
    "BTC": "BTC",
    "BITCOIN": "BTC",
    "LTC": "LTC",
    "BCH": "BCH",
    "DOGE": "DOGE",
    "ZEC": "ZEC",
    "ZCASH": "ZEC",
    "XMR": "XMR",
    "MONERO": "XMR",
    "DASH": "DASH",
  };

  static const _evmChainIds = <int, String>{
    1: "ETH",
    56: "BSC",
    137: "POLYGON",
    8453: "BASE",
    42161: "ARBITRUM",
    4663: "ROBINHOOD",
    43114: "AVAX",
  };

  String? chainKeyFor(CryptoCurrency currency) {
    final network = _networkKey(currency);
    if (network == null || network.trim().isEmpty) {
      return null;
    }

    final normalized = network.trim().toUpperCase();
    return _chainAliases[normalized] ?? normalized;
  }

  String? chainIdFor(CryptoCurrency currency, List<PegarouteChain> chains) {
    final catalog = <String, String>{for (final chain in chains) chain.id.toUpperCase(): chain.id};

    final mapped = chainKeyFor(currency);
    return mapped == null ? null : catalog[mapped];
  }

  PegarouteAsset? assetFor(
    CryptoCurrency currency, {
    required List<PegarouteChain> chains,
    required List<PegarouteToken> tokens,
  }) {
    final chain = chainIdFor(currency, chains);
    if (chain == null) {
      return null;
    }

    final native = _nativeToken(currency, chain, tokens);
    if (native != null) {
      return PegarouteAsset(chain: chain, token: native.id, isNative: true);
    }

    final contract = _contractFor(currency);
    if (contract == null) {
      return null;
    }

    final token = _tokenByContract(tokens, contract);
    if (token == null) {
      return null;
    }

    return PegarouteAsset(chain: chain, token: token.id, isNative: false);
  }

  String? _networkKey(CryptoCurrency currency) {
    if (currency is Erc20Token) {
      final tag = currency.tag?.trim();
      if (tag != null && tag.isNotEmpty) {
        return tag;
      }
      return _evmChainIds[currency.chainId];
    }
    if (currency is SPLToken) {
      return "SOL";
    }
    if (currency is TronToken) {
      return "TRX";
    }
    final tag = currency.tag?.trim();
    if (tag != null && tag.isNotEmpty) {
      return tag;
    }
    return currency.title;
  }

  PegarouteToken? _nativeToken(CryptoCurrency currency, String chain, List<PegarouteToken> tokens) {
    if (currency is Erc20Token || currency is SPLToken || currency is TronToken) {
      return null;
    }

    final title = currency.title.trim().toUpperCase();
    final candidate = chain == "ZEC" && (title == "TZEC" || title == "ZZEC") ? "ZEC" : title;
    for (final token in tokens) {
      if (token.id.contains("-")) {
        continue;
      }
      if (token.id.toUpperCase() == candidate) {
        return token;
      }
    }
    return null;
  }

  String? _contractFor(CryptoCurrency currency) {
    if (currency is Erc20Token) {
      return currency.contractAddress;
    }
    if (currency is SPLToken) {
      return currency.mintAddress;
    }
    if (currency is TronToken) {
      return currency.contractAddress;
    }

    return TokenUtilities.findErc20TokenForSwap(currency)?.contractAddress ??
        TokenUtilities.findSolanaTokenMint(currency) ??
        TokenUtilities.findTronTokenContract(currency);
  }

  PegarouteToken? _tokenByContract(List<PegarouteToken> tokens, String contract) {
    final needle = contract.trim().toLowerCase();
    if (needle.isEmpty) {
      return null;
    }
    for (final token in tokens) {
      final separator = token.id.lastIndexOf("-");
      if (separator < 0 || separator == token.id.length - 1) {
        continue;
      }
      if (token.id.substring(separator + 1).toLowerCase() == needle) {
        return token;
      }
    }
    return null;
  }
}
