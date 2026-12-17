import "package:cake_wallet/core/utilities.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/provider/xoswap/xoswap_api_schema.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_not_created_exception.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/utils/package_info.dart";
import "package:collection/collection.dart" show IterableDoubleExtension;
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/amount/money_double.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/utils/print_verbose.dart";

class XOSwapExchangeProvider extends ExchangeProvider {
  XOSwapExchangeProvider({super.proxyWrapper}) {
    _addAppVersionHeader();
  }

  Future<void> _addAppVersionHeader() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;
      _headers["App-Version"] = currentVersion;
    } catch (_) {}
  }

  static const _apiAuthority = "exchange.exodus.io";

  static final _headers = {"App-Name": "cake-labs"};

  late final _api = ProviderApi(
    proxyWrapper,
    authority: _apiAuthority,
    headers: _headers,
    errorMessage: (json) => (json["message"] ?? json["error"])?.toString(),
  );

  static final Map<int, String> _networkIdsByChainId = {};

  final _networks = <String, String>{
    "POL": "matic",
    "ETH": "ethereum",
    "BTC": "bitcoin",
    "BSC": "bsc",
    "SOL": "solana",
    "TRX": "tronmainnet",
    "ZEC": "zcash",
    "ADA": "cardano",
    "DOGE": "dogecoin",
    "XMR": "monero",
    "BCH": "bcash",
    "BSV": "bitcoinsv",
    "XRP": "ripple",
    "LTC": "litecoin",
    "EOS": "eosio",
    "XLM": "stellar",
    "BASE": "basemainnet",
    "ARB": "arbitrum",
    "TON": "ton",
    "AVAXC": "avalanchec",
    "OP": "optimism",
    "MON": "evm0x8f",
    "ARC": "arc",
    "SUI": "sui",
    "ALGO": "algorand",
  };

  static const _assetSymbols = <CryptoCurrency, String>{
    CryptoCurrency.usdtOp: "USD₮0",
    CryptoCurrency.usdtMon: "USD₮0",
    CryptoCurrency.usdcArc: "USDC.arc",
  };

  // Pin Circle's USDC as XOSwap also lists Tinyman's USDC on Algorand
  static const _assetIndexes = <CryptoCurrency, String>{CryptoCurrency.usdcAlgo: "31566704"};

  static const supportedTags = [
    "POL",
    "ETH",
    "BTC",
    "BSC",
    "SOL",
    "TRX",
    "ZEC",
    "ADA",
    "DOGE",
    "XMR",
    "BCH",
    "BSV",
    "XRP",
    "LTC",
    "EOS",
    "XLM",
    "BASE",
    "ARB",
  ];

  @override
  bool get supportsFixedRate => true;

  @override
  ExchangeProviderDescription get description => ExchangeProviderDescription.xoSwap;

  // Added networks are found by chain ID on XOSwap's own network list
  @override
  bool supportsCurrencyNetwork(CryptoCurrency currency) => true;

  Future<String?> _getAssets(CryptoCurrency currency) async {
    final addedNetworkChainId = EvmNativeCurrencies.getAddedNetworkChainId(currency);
    if (addedNetworkChainId != null) {
      return _getAddedNetworkAsset(currency, addedNetworkChainId);
    }

    if (currency.tag == null) {
      return currency.title;
    }
    // XOSwap lists other USDD contracts under this symbol
    if (currency.title.toUpperCase() == "USDD" && ["TRX", "ETH"].contains(currency.tag)) {
      return null;
    }
    try {
      final normalizedNetwork = _networks[currency.tag];
      if (normalizedNetwork == null) {
        return null;
      }

      final assetSymbol = _assetSymbols[currency];
      final assetIndex = _assetIndexes[currency];
      final assets = await _api.send(
        XOSwapAssetsRequest(networks: normalizedNetwork, query: assetSymbol ?? currency.title),
      );

      final asset = assets.firstWhereOrNull((asset) {
        if (assetIndex != null) {
          return asset.meta?["assetIndex"] == assetIndex;
        }
        if (assetSymbol != null) {
          return asset.symbol == assetSymbol;
        }
        return removeNonAlphanumeric(asset.symbol.toString()) == currency.title;
      });

      return asset?.id;
    } catch (e) {
      printV(e.toString());
      return null;
    }
  }

  Future<String?> _getAddedNetworkAsset(CryptoCurrency currency, int chainId) async {
    try {
      if (_networkIdsByChainId.isEmpty) {
        _networkIdsByChainId.addAll(await _api.send(const XOSwapNetworkIdsRequest()));
      }

      final network = _networkIdsByChainId[chainId];
      if (network == null) {
        return null;
      }

      // The native coin is the only asset without a contract, a token must match its contract
      final contractAddress =
          currency is Erc20Token ? currency.contractAddress.toLowerCase() : null;
      final assets = await _api.send(
        XOSwapAssetsRequest(networks: network, query: currency.title),
      );
      final matches = assets
          .where((asset) =>
              asset.meta?["contractAddress"]?.toString().toLowerCase() == contractAddress)
          .toList();

      return matches.length == 1 ? matches.single.id : null;
    } catch (e) {
      printV("XOSwap: Error finding ${currency.title} on chain $chainId: $e");
      return null;
    }
  }

  String removeNonAlphanumeric(String str) =>
      str.toUpperCase().replaceAll(RegExp(r"[^A-Z0-9]"), "");

  Future<List<XOSwapRate>> getRatesForPair({
    required CryptoCurrency from,
    required CryptoCurrency to,
  }) async {
    try {
      final curFrom = await _getAssets(from);
      final curTo = await _getAssets(to);
      if (curFrom == null || curTo == null) {
        return [];
      }
      return await _api.send(XOSwapPairRatesRequest(pairId: "${curFrom}_$curTo"));
    } catch (e) {
      printV(e.toString());
      return [];
    }
  }

  ExchangeLimits _exchangeLimitsFromRateList(CryptoCurrency from, List<XOSwapRate> rates) => ExchangeLimits(
        min: Money.trySafeParse(rates.map((rate) => rate.min.value).min, from),
        max: Money.trySafeParse(rates.map((rate) => rate.max.value).max, from),
      );


  @override
  Future<ExchangeLimits> fetchLimits({
    required CryptoCurrency from,
    required CryptoCurrency to,
    required bool isFixedRateMode,
  }) async {
    final rates = await getRatesForPair(from: from, to: to);
    if (rates.isEmpty) {
      throw Exception("No rates found for $from to $to");
    }

    return _exchangeLimitsFromRateList(from, rates);
  }

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    final rates = await getRatesForPair(from: request.depositCurrency, to: request.payoutCurrency);
    if (rates.isEmpty) {
      throw Exception("no rate from xoswap");
    }

    return ProviderRate(
      provider: description,
      rate: switch (request) {
        FloatingRateRequest(:final depositAmount) => ExchangeRate.fromAmounts(
          depositAmount,
          _bestPayout(rates, depositAmount).toMoney(request.payoutCurrency),
        ),
        FixedRateRequest(:final payoutAmount) => ExchangeRate.fromAmounts(
          _bestDeposit(rates, payoutAmount).toMoney(request.depositCurrency),
          payoutAmount,
        ),
      },
      limits: _exchangeLimitsFromRateList(request.depositCurrency, rates),
    );
  }

  double _bestPayout(List<XOSwapRate> rates, Money depositAmount) {
    final deposit = double.parse(depositAmount.toString());
    final payouts = [
      for (final rate in rates)
        if (deposit >= rate.min.value && deposit <= rate.max.value)
          deposit * rate.amount.value - rate.minerFee.value,
    ].where((payout) => payout > 0);

    if (payouts.isEmpty) {
      throw Exception("no xoswap rate accepts a deposit of $depositAmount");
    }
    return payouts.max;
  }

  double _bestDeposit(List<XOSwapRate> rates, Money payoutAmount) {
    final payout = double.parse(payoutAmount.toString());
    final deposits = [
      for (final rate in rates)
        if ((payout + rate.minerFee.value) / rate.amount.value case final deposit
            when deposit >= rate.min.value && deposit <= rate.max.value)
          deposit,
    ];

    if (deposits.isEmpty) {
      throw Exception("no xoswap rate can pay out $payoutAmount");
    }
    return deposits.min;
  }

  @override
  Future<Trade> createTrade({
    required TradeRequest request,
  }) async {
      final curFrom = await _getAssets(request.depositCurrency);
      final curTo = await _getAssets(request.payoutCurrency);

      if (curFrom == null || curTo == null) {
        throw TradeNotCreatedException(description);
      }

      final pairId = "${curFrom}_$curTo";

      final responseData = await _api.send(XOSwapCreateOrderRequest(pairId: pairId,
          fromAmount: request.depositAmount.toString(),
          fromAddress: request.refundAddress,
          toAmount: request.payoutAmount.toString(),
          toAddress: request.payoutAddress,
          toAddressTag: request.toAddressExtraId
      ));


      return Trade(
        depositAmount: Money.safeParse(responseData.amount.value, request.depositCurrency),
        payoutAmount: Money.safeParse(responseData.toAmount!.value, request.payoutCurrency),
        id: responseData.id,
        provider: description,
        refundAddress: responseData.fromAddress,
        state: responseData.status,
        createdAt: responseData.createdAt,
        payoutAddress: responseData.toAddress,
        fundingAddress: responseData.payInAddress,
        extraId: responseData.payInAddressTag,
        toAddressExtraId: request.toAddressExtraId,
      );
  }

  @override
  Future<Trade> updateTrade(Trade trade) async {
    final responseData = await _api.send(
      XOSwapOrderRequest(id: trade.id),
      mapError: (e) => switch (e.json) {
        {"code": "NOT_FOUND"} => Exception("Trade not found"),
        _ => null,
      },
    );


    return trade.copyWith(
      refundAddress: responseData.fromAddress,
      fundingAddress: responseData.payInAddress,
      depositAmount: Money.safeParse(responseData.amount.value, trade.depositCurrency),
      payoutAmount: responseData.toAmount?.value != null ? Money.safeParse(
          responseData.toAmount!.value, trade.payoutCurrency) : null,
      state: responseData.status,
      createdAt: responseData.createdAt,
      payoutAddress: responseData.toAddress,
      extraId: responseData.payInAddressTag,
    );
  }

}
