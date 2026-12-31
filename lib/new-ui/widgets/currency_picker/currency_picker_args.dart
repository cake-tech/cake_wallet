import "package:cake_wallet/evm/evm.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/currency_groups.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/tron_token.dart";
import "package:cw_core/wallet_type.dart";

const _externalChains = {
  "ALGO": (name: "Algorand", icon: "algorand"),
  "APT": (name: "Aptos", icon: "aptos"),
  "ARC": (name: "Arc", icon: "arc"),
  "AVAXC": (name: "Avalanche", icon: "avax"),
  "CELO": (name: "Celo", icon: "celo"),
  "KAIA": (name: "Kaia", icon: "kaia"),
  "LINEA": (name: "Linea", icon: "linea"),
  "MON": (name: "Monad", icon: "monad"),
  "NEAR": (name: "NEAR", icon: "near"),
  "OP": (name: "Optimism", icon: "optimism"),
  "PLASMA": (name: "Plasma", icon: "plasma"),
  "SCROLL": (name: "Scroll", icon: "scroll"),
  "STARKNET": (name: "Starknet", icon: "starknet"),
  "SUI": (name: "Sui", icon: "sui"),
  "TON": (name: "TON", icon: "ton"),
  "XLAYER": (name: "X Layer", icon: "xlayer"),
  "XLM": (name: "Stellar", icon: "stellar"),
  "XRP": (name: "XRP Ledger", icon: "xrp"),
  "ZKSYNC": (name: "ZKsync Era", icon: "zksync"),
};

String chainNameForCurrency(CryptoCurrency c) {
  if (c == CryptoCurrency.btcln) {
    return "Lightning";
  }
  final wt = cryptoCurrencyOrTokenToWalletType(c);
  return wt != null
      ? walletTypeToString(wt)
      : (_externalChains[c.network]?.name ?? c.tag ?? c.fullName ?? c.title);
}

String? chainBadgePathForCurrency(CryptoCurrency currency) {
  if (currency.chainIconPath != null || currency.tag == null) {
    return currency.chainIconPath;
  }

  final icon = _externalChains[currency.tag]?.icon;
  if (icon == null) {
    return CryptoCurrency.safeParseCurrencyFromString(currency.tag)?.chainIconPath;
  }

  final usesNetworkIcon = currency.iconPath == externalChainIconPath(currency);
  return usesNetworkIcon ? null : "assets/new-ui/chain_badges/$icon.svg";
}

String? externalChainIconPath(CryptoCurrency c) {
  final icon = _externalChains[c.network]?.icon;
  return icon == null ? null : "assets/new-ui/crypto_full_icons/$icon.svg";
}

String assetNameForCurrency(CryptoCurrency c) => c == CryptoCurrency.btcln
    ? (CryptoCurrency.btc.fullName ?? CryptoCurrency.btc.title)
    : (c.fullName ?? c.title);

final Set<String> _stablecoinSymbols = {
  for (final c in CryptoCurrency.all)
    if (c.groups.contains(CurrencyGroups.stablecoin)) c.title.toUpperCase(),
};

bool isTrustedStablecoin(CryptoCurrency c) =>
    (c.groups.contains(CurrencyGroups.stablecoin) ||
        _stablecoinSymbols.contains(c.title.toUpperCase())) &&
    !c.isPotentialScam;

bool hasBuiltInStablecoinSymbol(CryptoCurrency c) =>
    _stablecoinSymbols.contains(c.title.toUpperCase());

const _popularStablecoinSymbols = ["USDC", "USDT", "DAI", "USDS", "USDE"];
const _euroStablecoinSymbols = ["DEURO", "EURC"];
const _groupNames = {"USDC": "USD Coin", "USDC.E": "Bridged USDC", "USDT": "Tether"};

String groupedAssetName(CryptoCurrency c) =>
    _groupNames[c.title.toUpperCase()] ?? assetNameForCurrency(c);

({List<CryptoCurrency> popular, List<CryptoCurrency> euro, List<CryptoCurrency> other})
    groupStablecoins(List<CryptoCurrency> stablecoins) {
  List<CryptoCurrency> filterBySymbols(List<String> symbols) => [
        for (final symbol in symbols) ...stablecoins.where((c) => c.title.toUpperCase() == symbol),
      ];
  final curated = {..._popularStablecoinSymbols, ..._euroStablecoinSymbols};
  return (
    popular: filterBySymbols(_popularStablecoinSymbols),
    euro: filterBySymbols(_euroStablecoinSymbols),
    other:
        stablecoins.where((c) => !curated.contains(c.title.toUpperCase())).toList(growable: false),
  );
}

const _kEvmDefaultTokenNatives = <CryptoCurrency>[
  CryptoCurrency.baseEth,
  CryptoCurrency.arbEth,
  CryptoCurrency.maticpoly,
];

void appendEvmDefaultTokens(List<CryptoCurrency> into) {
  if (evm == null) {
    return;
  }
  String keyFor(CryptoCurrency c) {
    final wt = cryptoCurrencyOrTokenToWalletType(c);
    final chain = wt?.toString() ?? (c.tag ?? "").toUpperCase();
    return "${c.title.toUpperCase()}|$chain";
  }

  final seen = <String>{for (final c in into) keyFor(c)};
  for (final native in _kEvmDefaultTokenNatives) {
    final chainId = getChainIdByCryptoCurrency(native);
    if (chainId == null) {
      continue;
    }
    for (final t in evm!.getDefaultTokensByChainId(chainId)) {
      if (seen.add(keyFor(t))) {
        into.add(t);
      }
    }
  }
}

class CurrencyPickerBalance {
  const CurrencyPickerBalance({required this.amount, this.fiatValue});

  final Money amount;
  final Money? fiatValue;
}

String? _assetAddressKey(CryptoCurrency c) {
  if (c is Erc20Token) {
    return c.contractAddress.toLowerCase();
  }
  if (c is TronToken) {
    return c.contractAddress.toLowerCase();
  }
  if (c is SPLToken) {
    return c.mintAddress.toLowerCase();
  }
  return null;
}

CurrencyPickerBalance? balanceForAsset(
  Map<CryptoCurrency, CurrencyPickerBalance>? balances,
  CryptoCurrency asset,
) {
  if (balances == null || balances.isEmpty) {
    return null;
  }

  final direct = balances[asset];
  if (direct != null) {
    return direct;
  }

  final addressKey = _assetAddressKey(asset);
  if (addressKey != null) {
    for (final entry in balances.entries) {
      if (_assetAddressKey(entry.key) == addressKey) {
        return entry.value;
      }
    }
    return null;
  }

  final title = asset.title.toUpperCase();
  final tag = asset.tag?.toUpperCase();
  CurrencyPickerBalance? byTitle;
  for (final entry in balances.entries) {
    if (entry.key.title.toUpperCase() == title && entry.key.tag?.toUpperCase() == tag) {
      if (byTitle != null) {
        return null;
      }
      byTitle = entry.value;
    }
  }
  return byTitle;
}

enum RecentsSource { none, trades, orders }

class CurrencyPickerArgs {
  const CurrencyPickerArgs({
    this.selected,
    required this.items,
    this.showStablesHeader = true,
    this.balanceByAsset,
    this.filterByNetwork,
    this.currentNetwork,
    this.assetGroup,
    required this.onSelected,
    required this.symbolResolver,
    this.recentsSource = RecentsSource.none,
    this.useSingleNetworkLayout = false,
    this.walletName,
    this.otherAssets,
  });

  final CryptoCurrency? selected;
  final List<CryptoCurrency> items;
  final WalletType? filterByNetwork;
  final WalletType? currentNetwork;
  final String? Function(CryptoCurrency)? assetGroup;
  final bool showStablesHeader;
  final void Function(CryptoCurrency) onSelected;
  final String Function(CryptoCurrency) symbolResolver;
  final Map<CryptoCurrency, CurrencyPickerBalance>? balanceByAsset;
  final RecentsSource recentsSource;
  final bool useSingleNetworkLayout;
  final String? walletName;
  final CurrencyPickerArgs? otherAssets;
}
