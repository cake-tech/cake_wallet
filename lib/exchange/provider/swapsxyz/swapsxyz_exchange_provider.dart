import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/core/utilities.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/provider/swapsxyz/swapsxyz_api_schema.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/utils/token_utilities.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:meta/meta.dart";

class SwapsXyzTrade extends RoutableTrade {
  SwapsXyzTrade({
    required this.vmId, required this.needToRegister,
    required this.sourceTokenAddress,
    required this.sourceTokenDecimals,
    required this.sourceTokenAmountRaw,
    required this.requiresTokenApproval,
    required super.fundingAddress,
    required super.state,
    required super.depositAmount,
    required super.payoutAmount,
    required super.id,
    required super.provider,
    required super.payoutAddress,
    required super.refundAddress,

    required super.routerData,
    required super.routerValue,
    super.router,
    super.createdAt,
    super.expiredAt,
    super.extraId,
    super.outputTransaction,
    super.walletId,
    super.toAddressExtraId,
    super.password,
    super.providerId,
    super.memo,
    super.txId,
    super.isRefund,
  }) : super();

  final bool needToRegister;
  final String sourceTokenAddress;
  final int sourceTokenDecimals;
  final SwapsXyzVmId vmId;
  final String sourceTokenAmountRaw;
  final bool requiresTokenApproval;
}

class SwapsXyzExchangeProvider extends LimitsCacheExchangeProvider
    implements TransactionCreationExchangeProvider, TransactionRegistrationExchangeProvider {
  SwapsXyzExchangeProvider({
    required SettingsStore settingsStore,
    super.proxyWrapper,
    @visibleForTesting List<Duration>? registrationRetryDelays,
  }) : _settingsStore = settingsStore,
       _registrationRetryDelays = registrationRetryDelays ?? _defaultRegistrationRetryDelays;

  final SettingsStore _settingsStore;

  // swaps.xyz may not have seen a tx broadcast a moment ago
  static const _defaultRegistrationRetryDelays = [
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];
  final List<Duration> _registrationRetryDelays;

  static final List<CryptoCurrency> _notSupportedAsSourceToken = [
    CryptoCurrency.sol,
    ...CryptoCurrency.all.where(
      (c) => (c.tag ?? "").toUpperCase() == "SOL" || c.tag == CryptoCurrency.bnb.tag,
    ),
  ];

  @override
  bool get supportsExternalSend => false;

  @override
  bool get saveBeforeRegister => false;

  static const _evmNatives = [
    CryptoCurrency.eth,
    CryptoCurrency.maticpoly,
    CryptoCurrency.baseEth,
    CryptoCurrency.arbEth,
    CryptoCurrency.avaxc,
  ];

  // Swaps.xyz lists these as "USD₮0" or beside a bridged/legacy "USDC"/"USDT"
  static const _pinnedAddresses = <CryptoCurrency, String>{
    CryptoCurrency.usdcOp: "0x0b2C639c533813f4Aa9D7837CAf62653d097Ff85",
    CryptoCurrency.usdtOp: "0x01bFF41798a0BcF287b996046Ca68b395DbC1071",
    CryptoCurrency.usdtPlasma: "0xB8CE59FC3717ada4C02eaDF9682A9e934F625ebb",
  };

  static const _transferSig = "0xa9059cbb";
  static const _swapAndExecuteSig = "0x9be111d1";

  static const _apiKey = secrets.swapsXyzApiKey;
  static const _baseUrl = "api-v2.swaps.xyz";

  late final _api = ProviderApi(
    proxyWrapper,
    authority: _baseUrl,
    headers: {"x-api-key": _apiKey},
    errorMessage: SwapsXyzErrorResponse.messageOf,
  );

  static final _supportedChainList = <SwapsXyzChain>[];
  final Map<int, List<TokenPathInfo>> _tokensCache = {};
  final Set<int> _tokenListChainIds = {};

  @override
  bool get supportsFixedRate => false;

  @override
  ExchangeProviderDescription get description => ExchangeProviderDescription.swapsXyz;

  // Added networks are matched by chain ID on Swaps.xyz's own chain list
  @override
  bool supportsCurrencyNetwork(CryptoCurrency currency) => true;

  @override
  Future<ExchangeLimits> fetchLimits({
    required CryptoCurrency from,
    required CryptoCurrency to,
    required bool isFixedRateMode,
  }) async {
    final chains = await _getSupportedChains();
    if (chains.isEmpty) {
      throw Exception("Failed to fetch supported chains");
    }

    final fromToUse = isFixedRateMode ? to : from;
    final toToUse = isFixedRateMode ? from : to;

    final srcChain = _findChainByCurrency(fromToUse, chains);
    final dstChain = _findChainByCurrency(toToUse, chains);

    await _ensureTokensCached(fromChain: srcChain, toChain: dstChain, from: fromToUse, to: toToUse);

    final srcToken = _getTokenAddress(currency: fromToUse, chain: srcChain);
    final dstToken = _getTokenAddress(currency: toToUse, chain: dstChain);

    final body = await _api.send(
      SwapsXyzPathsRequest(
        srcChainId: srcChain.chainId.toString(),
        srcToken: srcToken,
        dstChainId: dstChain.chainId.toString(),
        dstToken: dstToken,
      ),
    );

    if (body.paths.isEmpty) {
      throw Exception("No paths for ${fromToUse.title} -> ${toToUse.title}");
    }

    final int requestedDstId = dstChain.chainId;

    SwapsXyzChainPath? path = body.paths.firstWhereOrNull((p) => p.chainId == requestedDstId);

    path ??= body.paths.firstWhere(
      (p) => (p.tokens is List) || p.amountLimits != null,
      orElse: () => body.paths.first,
    );

    if (isFixedRateMode && !path.supportsExactAmountOut) {
      throw Exception("This route does not support fixed receive (exact-amount-out)");
    }
    if (!isFixedRateMode && !path.supportsExactAmountIn) {
      throw Exception("This route does not support exact send (exact-amount-in)");
    }

    if (isFixedRateMode) {
      final tokensField = path.tokens;

      if (tokensField.isNotEmpty) {
        final tokens = tokensField.tokens!;
        final wantSym = _normalizeCakeNativeTokenName(toToUse.title).toUpperCase();
        final wantAddr = dstToken.toLowerCase();

        final match = tokens.firstWhereOrNull((t) {
          final sym = t.symbol.toUpperCase();
          final addr = t.address.toLowerCase();
          return sym == wantSym || (addr.isNotEmpty && addr == wantAddr);
        });

        if (match != null) {
          return ExchangeLimits(
            min: Money.trySafeParse(match.minAmount, from),
            max: Money.trySafeParse(match.maxAmount, from),
          );
        }
      }
    }
    return ExchangeLimits(
      min: Money.trySafeParse(path.amountLimits?.minAmount, from),
      max: Money.trySafeParse(path.amountLimits?.maxAmount, from),
    );
  }

  Future<SwapsXyzChainPath?> _pickPath({
    required int srcChainId,
    required String srcToken,
    required int dstChainId,
    required String dstToken,
  }) async {
    try {
      final response = await _api.send(
        SwapsXyzPathsRequest(
          srcChainId: srcChainId.toString(),
          srcToken: srcToken,
          dstChainId: dstChainId.toString(),
          dstToken: dstToken,
        ),
      );
      return response.paths.firstOrNull;
    } on ProviderHttpException {
      return null;
    }
  }

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    if (_notSupportedAsSourceToken.contains(request.depositCurrency)) {
      throw Exception(
        "fetchRate: source token ${request.depositCurrency.symbol} is not supported as source token",
      );
    }

    if(_notSupportedAsSourceToken.contains(request.payoutCurrency)) {
      throw Exception(
        "fetchRate: source token ${request.payoutCurrency.symbol} is not supported as destination token",
      );
    }

    final chains = await _getSupportedChains();
    if (chains.isEmpty) {
      throw Exception("chains.isEmpty");
    }

    final srcChain = _findChainByCurrency(request.depositCurrency, chains);
    final dstChain = _findChainByCurrency(request.payoutCurrency, chains);

    await _ensureTokensCached(
      fromChain: srcChain,
      toChain: dstChain,
      from: request.depositCurrency,
      to: request.payoutCurrency,
    );

    final srcToken = _getTokenAddress(currency: request.depositCurrency, chain: srcChain);
    final dstToken = _getTokenAddress(currency: request.payoutCurrency, chain: dstChain);

    if (request is FixedRateRequest) {
      final path = await _pickPath(
        srcChainId: srcChain.chainId,
        srcToken: srcToken,
        dstChainId: dstChain.chainId,
        dstToken: dstToken,
      );
      if (path == null || !path.supportsExactAmountOut) {
        throw Exception(
          "fetchRate: route does not support exact-amount-out for ${request.depositCurrency.symbol} -> ${request.payoutCurrency.title}",
        );
      }
    }

    final decimals = request is FixedRateRequest
        ? _chainDecimals(request.payoutCurrency, dstChain, dstToken)
        : _chainDecimals(request.depositCurrency, srcChain, srcToken);

    final data = await _api.send(
      SwapsXyzQuoteRequest(
        srcChainId: srcChain.chainId.toString(),
        srcToken: srcToken,
        dstChainId: dstChain.chainId.toString(),
        dstToken: dstToken,
        amount: _toChainUnits(request.amount, decimals).toString(),
        swapDirection: switch (request) {
          FloatingRateRequest() => .exactAmountIn,
          FixedRateRequest() => .exactAmountOut,
        },
      ),
    );

    _checkDecimals(request is FixedRateRequest ? data.amountOut : data.amountIn, decimals);

    return ProviderRate(
      provider: description,
      rate: switch (request) {
        FloatingRateRequest() => ExchangeRate.fromAmounts(
          request.amount,
          data.amountOut.toMoney(request.payoutCurrency),
        ),
        FixedRateRequest() => ExchangeRate.fromAmounts(
          data.amountIn.toMoney(request.depositCurrency),
          request.amount,
        ),
      },
      limits: await getLimits(
        from: request.depositCurrency,
        to: request.payoutCurrency,
        isFixedRateMode: request is FixedRateRequest,
      ),
    );
  }

  @override
  Future<Trade> createTrade({required TradeRequest request}) async {
    final sender = request.refundAddress.trim();
    final recipient = request.payoutAddress.trim();
    if (sender.isEmpty || recipient.isEmpty) {
      throw Exception("Sender (refundAddress) or recipient (toAddress) is empty");
    }

    final chains = await _getSupportedChains();
    if (chains.isEmpty) {
      throw Exception("Failed to fetch supported chains");
    }
    final srcChain = _findChainByCurrency(request.depositCurrency, chains);
    final dstChain = _findChainByCurrency(request.payoutCurrency, chains);

    await _ensureTokensCached(
      fromChain: srcChain,
      toChain: dstChain,
      from: request.depositCurrency,
      to: request.payoutCurrency,
    );

    final srcToken = _getTokenAddress(currency: request.depositCurrency, chain: srcChain);
    final dstToken = _getTokenAddress(currency: request.payoutCurrency, chain: dstChain);

    final amount = request.isFixedRate
        ? request.payoutAmount
        : request.depositAmount;
    final decimals = request.isFixedRate
        ? _chainDecimals(request.payoutCurrency, dstChain, dstToken)
        : _chainDecimals(request.depositCurrency, srcChain, srcToken);

    final data = await _api.send(
      SwapsXyzActionRequest(
        actionType: .swapAction,
        sender: sender,
        srcChainId: srcChain.chainId.toString(),
        srcToken: srcToken,
        dstChainId: dstChain.chainId.toString(),
        dstToken: dstToken,
        slippage: "300",
        swapDirection: request.isFixedRate ? .exactAmountOut : .exactAmountIn,
        amount: _toChainUnits(amount, decimals).toString(),
        recipient: recipient,
      ),
    );

    _checkDecimals(request.isFixedRate ? data.amountOut : data.amountIn, decimals);

    final txId = data.txId;

    final vmId = data.vmId;
    final txObj = data.tx;

    final txTo = txObj["to"]?.toString();
    final routerData = txObj["data"]?.toString();

    // Allow only:
    // - null (native / deposit-address flow)
    // - '0x' (no call data)
    // - ERC20 transfer(0xa9059cbb) selector
    // - swapAndExecute(0x9be111d1) selector
    final isAllowed =
        routerData == null ||
        routerData == "0x" ||
        _decodeMethodSelector(routerData) == _transferSig ||
        _decodeMethodSelector(routerData) == _swapAndExecuteSig;

    if (!isAllowed) {
      throw Exception("Does not support that method selector");
    }

    final txValue = txObj["value"]?.toString() ?? "0";

    if (txId.isEmpty) {
      throw Exception("No txId returned by getAction");
    }

    final needToRegisterInSwapXyz =
        data.requiresRegisterTransaction ||
        vmId != .evm ||
        (data.bridgeIds ?? []).any((id) => id.startsWith("alt-vm"));

    return SwapsXyzTrade(
      state: TradeState.created,
      depositAmount: request.depositAmount,
      payoutAmount: request.payoutAmount,
      fundingAddress: txTo ?? "",
      createdAt: DateTime.now(),
      id: txId,
      provider: description,
      payoutAddress: request.payoutAddress,
      refundAddress: request.refundAddress,
      routerData: routerData ?? "",
      routerValue: txValue,
      router: srcChain.chainId.toString(),
      providerId: vmId.name,
      vmId: vmId,
      needToRegister: needToRegisterInSwapXyz,
      sourceTokenAddress: data.amountIn.address,
      sourceTokenDecimals: data.amountIn.decimals,
      sourceTokenAmountRaw: data.amountInMax.amount.toString(),
      requiresTokenApproval: data.requiresTokenApproval,
    );
  }

  /// Alt-vm routes are only picked up once their source tx is registered with Swaps.xyz.
  @override
  Future<Trade> registerTransaction(Trade trade, String txHash) async {
    trade as SwapsXyzTrade;

    if (!trade.needToRegister) {
      return trade;
    }

    int attempt = 0;
    while (true) {
      try {
        await _register(trade.id, txHash);
        return trade;
      } catch (e) {
        if (attempt >= _registrationRetryDelays.length) {
          rethrow;
        }
        printV("swaps.xyz registration of $txHash failed, retrying: $e");
        await Future<void>.delayed(_registrationRetryDelays[attempt++]);
      }
    }
  }

  Future<void> _register(String txId, String txHash) async {
    final response = await _api.send(SwapsXyzTxRegistrationRequest(txId: txId, txHash: txHash));
    final result = response.firstOrNull;

    if (result?.success != true) {
      throw Exception("Swaps.xyz didn't accept the registration of $txHash: ${result?.error}");
    }
  }

  @override
  Future<Trade> updateTrade(Trade trade) async {
    final data = await _api.send(SwapsXyzStatusRequest(txId: trade.id));

    return trade.copyWith(
      id: data.txId,
      provider: description,
      fundingAddress: data.srcTx?.toAddress,
      payoutAddress: data.dstTx?.toAddress,
      txId: data.srcTx?.txHash,
      state: data.status.toState,
      createdAt: data.srcTx?.timestamp ?? data.dstTx?.timestamp,
      refundAddress: data.sender,
      depositAmount: data.srcTx?.paymentToken?.toMoney(trade.depositCurrency),
      payoutAmount: data.dstTx?.paymentToken?.toMoney(trade.payoutCurrency),
    );
  }

  /// Swaps.xyz counts in the token's on-chain decimals, which aren't always Cake's
  int _chainDecimals(CryptoCurrency currency, SwapsXyzChain chain, String token) =>
      _tokensCache[chain.chainId]
          ?.firstWhereOrNull(
            (t) =>
                (t.address ?? "0x0000000000000000000000000000000000000000").toLowerCase() ==
                token.toLowerCase(),
          )
          ?.decimals ??
      currency.decimals;

  static BigInt _toChainUnits(Money amount, int decimals) => decimals >= amount.decimals
      ? amount.amount * BigInt.from(10).pow(decimals - amount.decimals)
      : amount.amount ~/ BigInt.from(10).pow(amount.decimals - decimals);

  static void _checkDecimals(SwapsXyzPayment echoed, int sent) {
    if (echoed.decimals != sent) {
      throw Exception(
        "Swaps.xyz counts ${echoed.symbol} in ${echoed.decimals} decimals, the amount was sent in $sent",
      );
    }
  }

  // Load & cache supported chains once
  Future<List<SwapsXyzChain>> _getSupportedChains() async {
    if (_supportedChainList.isNotEmpty) {
      return _supportedChainList;
    }
    try {
      final data = await _api.send(const SwapsXyzChainListRequest());
      _supportedChainList
        ..clear()
        ..addAll(data);
      return _supportedChainList;
    } catch (e) {
      printV(e);
      return [];
    }
  }

  Future<void> _ensureTokensCached({
    required SwapsXyzChain fromChain,
    required SwapsXyzChain toChain,
    required CryptoCurrency from,
    required CryptoCurrency to,
  }) async {
    for (final chainId in {fromChain.chainId, toChain.chainId}) {
      if (!_tokenListChainIds.contains(chainId)) {
        await _fetchAndCacheTokens(srcChainId: chainId);
      }
    }
  }

  Future<void> _fetchAndCacheTokens({required int srcChainId}) async {
    // getPaths can answer "all" for EVM chains without token addresses
    try {
      final response = await _api.send(SwapsXyzTokenListRequest(chainId: srcChainId.toString()));
      _mergeCache(srcChainId, response.tokens.map(TokenPathInfo.fromTokenInfo).toList());
      _tokenListChainIds.add(srcChainId);
    } catch (e) {
      printV("getTokenList failed: $e");
    }

    final SwapsXyzPathsResponse body;
    try {
      body = await _api.send(
        SwapsXyzPathsRequest(
          srcChainId: srcChainId.toString(),
          // Native placeholder
          srcToken: "0x0000000000000000000000000000000000000000",
        ),
      );
    } catch (e) {
      printV("getPaths failed: $e");
      return;
    }

    // Always cache the source chain's native token
    if (body.srcToken.symbol.isNotEmpty) {
      // Treat native token as address = null so _getTokenAddress() emits zero-address
      _mergeCache(srcChainId, [TokenPathInfo.fromToken(body.srcToken, dropNativeAddress: true)]);
    }

    for (final path in body.paths) {
      // "all" -> cache empty list to indicate all tokens supported
      if (path.tokens.isAll) {
        _tokensCache[path.chainId] ??= <TokenPathInfo>[];
      } else if (path.tokens.isNotEmpty) {
        _mergeCache(path.chainId, path.tokens.tokens!.map(TokenPathInfo.fromToken).toList());
      }
    }
  }

  // Keep distinct decimal representations of a token, such as native and ERC20 USDC on Arc.
  void _mergeCache(int chainId, List<TokenPathInfo> incoming) {
    final existing = _tokensCache[chainId] ?? const <TokenPathInfo>[];
    final bySymbol = <(String, int?), TokenPathInfo>{
      for (final t in existing) (t.symbol, t.decimals): t,
    };

    for (final t in incoming) {
      final key = (t.symbol, t.decimals);
      final cur = bySymbol[key];
      if (cur == null) {
        bySymbol[key] = t;
      } else {
        // If incoming has a real address, prefer it
        final hasBetterAddr =
            (t.address != null && t.address!.isNotEmpty) &&
            (cur.address == null || cur.address!.isEmpty);
        if (hasBetterAddr) {
          bySymbol.remove(key);
          bySymbol[key] = t;
        }
      }
    }

    _tokensCache[chainId] = bySymbol.values.toList();
  }

  String _normalizeCakeNativeTokenName(String title) {
    final name = title.toUpperCase();
    return switch (name) {
      "ZZEC" => "ZEC",
      _ => name,
    };
  }

  String _getTokenAddress({required CryptoCurrency currency, required SwapsXyzChain chain}) {
    if (EvmNativeCurrencies.isAddedNetworkCurrency(currency)) {
      return currency is Erc20Token
          ? currency.contractAddress
          : "0x0000000000000000000000000000000000000000";
    }

    // Polygon also lists POL as an ERC-20, which needs an approval
    if (_evmNatives.contains(currency)) {
      return "0x0000000000000000000000000000000000000000";
    }

    final knownContract = TokenUtilities.findErc20TokenForSwap(currency)?.contractAddress ??
        TokenUtilities.findTronTokenContract(currency);
    if (knownContract != null) {
      return knownContract;
    }

    final pinnedAddress = _pinnedAddresses[currency];
    if (pinnedAddress != null) {
      return pinnedAddress;
    }

    final symbol = _normalizeCakeNativeTokenName(currency.title);
    final list = _tokensCache[chain.chainId];

    if (list != null && list.isNotEmpty) {
      final decimalsFirst = [
        ...list.where((t) => t.decimals == currency.decimals),
        ...list.where((t) => t.decimals != currency.decimals),
      ];
      for (final t in decimalsFirst) {
        if (t.symbol == symbol && t.address != null && t.address!.isNotEmpty) {
          return t.address!;
        } else if (t.symbol == symbol && (t.address == null)) {
          // Native token on this chain
          return "0x0000000000000000000000000000000000000000";
        }
      }
    }

    return symbol;
  }

  Map<String, dynamic>? findTokenBySymbol({required String title, required List<dynamic> tokens}) {
    final reqSymbol = title.toUpperCase();
    for (final token in tokens) {
      final map = token as Map<String, dynamic>;
      final symbol = (map["symbol"] as String?)?.toUpperCase();
      if (symbol == reqSymbol) {
        return map;
      }
    }
    return null;
  }

  SwapsXyzChain _findChainByCurrency(CryptoCurrency cur, List<SwapsXyzChain> chains) {
    final addedNetworkChainId = EvmNativeCurrencies.getAddedNetworkChainId(cur);
    if (addedNetworkChainId != null) {
      // Only evm entries, alt-vm ones like Cronos key the native coin by a special address
      return chains.firstWhere(
        (c) => c.chainId == addedNetworkChainId && c.vmId == SwapsXyzVmId.evm,
        orElse: () => throw Exception("Swaps.xyz does not support ${cur.title} on this network"),
      );
    }

    final network = _normalizeCakeNetwork(cur.tag ?? cur.title);
    return chains.firstWhere(
      (c) => c.name.toUpperCase() == network,
      orElse: () => throw Exception("Unsupported chain for ${cur.title}"),
    );
  }

  String _normalizeCakeNetwork(String network) => switch (network.toUpperCase()) {
    "ETH" => "ETHEREUM",
    "BSC" => "BNB SMART CHAIN",
    "POL" => "POLYGON",
    "AVAXC" => "AVALANCHE",
    "TRX" => "TRON",
    "SOL" => "SOLANA",
    "CRO" => "CRONOS",
    "ADA" => "CARDANO",
    "KAS" => "KASPA",
    "OP" => "OPTIMISM",
    "BCH" => "BITCOIN CASH",
    "ARB" => "ARBITRUM",
    _ => network.toUpperCase(),
  };

  String _decodeMethodSelector(String s) =>
      (s.startsWith("0x") && s.length >= 10) ? s.substring(0, 10) : "";

  @override
  Future<PendingTransaction?> createTransaction(WalletBase wallet, Trade trade) async {
    trade as SwapsXyzTrade;

    final routerTo = trade.fundingAddress;
    final routerData = trade.routerData;

    if (routerData.isEmpty || routerData == "0x") {
      return null;
    }

    // a plain send to the router would drop the calldata and strand the funds
    if (!isEVMCompatibleChain(wallet.type)) {
      throw Exception("Swaps.xyz route needs a contract call ${wallet.type} wallets can't make");
    }

    final tokenContract = trade.sourceTokenAddress.toLowerCase();
    final priority = _settingsStore.getPriority(wallet.type, chainId: wallet.chainId);
    final routerValueWei = BigInt.tryParse(trade.routerValue) ?? BigInt.zero;
    final requiredAmount =
        BigInt.tryParse(trade.sourceTokenAmountRaw.replaceAll("n", "")) ?? BigInt.zero;

    final selector = _decodeMethodSelector(routerData);
    const transferSig = "0xa9059cbb";
    const swapAndExecuteSig = "0x9be111d1";

    // Direct Transfer (Simple routing, no approval needed)
    if (selector == transferSig) {
      _ensureSufficientBalance(wallet, trade, tokenContract, requiredAmount, BigInt.zero);
      return evm!.createRawCallDataTransaction(
        wallet,
        routerTo,
        routerData,
        Money.zero(wallet.currency),
        priority,
        useBlinkProtection: canSupportBlinkProtection(wallet.chainId)
            ? _settingsStore.useBlinkProtection
            : false,
      );
    }

    // Smart Swap (Requires Approval)
    if (selector == swapAndExecuteSig) {
      _ensureSufficientBalance(wallet, trade, tokenContract, requiredAmount, routerValueWei);

      Future<PendingTransaction> buildSwap() {
        printV("[Swaps.xyz sending flow] Building swap transaction");
        return evm!.createRawCallDataTransaction(
          wallet,
          routerTo,
          routerData,
          Money(routerValueWei, wallet.currency),
          priority,
          sourceTokenAddress: tokenContract,
          sourceTokenAmount: requiredAmount,
          useBlinkProtection: canSupportBlinkProtection(wallet.chainId)
              ? _settingsStore.useBlinkProtection
              : false,
        );
      }

      final needsApproval = tokenContract.isNotEmpty && requiredAmount > BigInt.zero
          ? await evm!.isApprovalRequired(wallet, tokenContract, routerTo, requiredAmount)
          : false;

      printV(
        "[Swaps.xyz sending flow] Approval required: $needsApproval for token ${trade.depositAmount.serialized} with amount $requiredAmount",
      );

      if (!needsApproval) {
        return buildSwap();
      }

      // USDT Approval Flow (Special Case). We must reset allowance to 0 first.
      final isUSDTMainnet =
          wallet.chainId == 1 &&
          tokenContract.toLowerCase() == "0xdac17f958d2ee523a2206206994597c13d831ec7";
      final currentAllowance =
          isUSDTMainnet ? await evm!.getAllowance(wallet, tokenContract, routerTo) : null;
      final needsReset = currentAllowance != null && currentAllowance > BigInt.zero;

      if (needsReset) {
        printV(
          "[Swaps.xyz sending flow] currentAllowance USDT: $currentAllowance. Resetting to 0 before setting new allowance.",
        );
      }

      Future<PendingTransaction> buildApproval(BigInt amount) async {
        final approvalTx = await buildApprovalNeeded(
          wallet: wallet,
          spender: routerTo,
          tokenContract: tokenContract,
          requiredAmount: amount,
          sourceTokenDecimals: trade.sourceTokenDecimals,
          priority: priority,
        );

        if (approvalTx == null) {
          throw Exception("Failed to build approval transaction");
        }
        return approvalTx;
      }

      Future<void> sendApproval(PendingTransaction approvalTx, BigInt amount) async {
        printV(
          "[Swaps.xyz sending flow] Submitting approval transaction for token ${trade.depositAmount.serialized} with amount $amount",
        );
        await approvalTx.commit();

        final isReset = amount == BigInt.zero;
        final isApproved = await _waitForApprovalUpdate(
          wallet: wallet,
          tokenContract: tokenContract,
          spender: routerTo,
          requiredAmount: amount,
          waitForExactMatch: isReset,
        );

        if (!isApproved) {
          throw Exception(
            isReset
                ? "Failed to reset USDT allowance. Please try again."
                : "Approval transaction failed or timed out on-chain. Try again.",
          );
        }
        printV("[Swaps.xyz sending flow] Approval to $amount confirmed on-chain.");
      }

      final firstApproval = await buildApproval(needsReset ? BigInt.zero : requiredAmount);

      return _ApproveThenSwapTransaction(firstApproval, () async {
        await sendApproval(firstApproval, needsReset ? BigInt.zero : requiredAmount);
        if (needsReset) {
          await sendApproval(await buildApproval(requiredAmount), requiredAmount);
        }

        final swapTx = await buildSwap();
        await swapTx.commit();
        return swapTx;
      });
    }

    throw Exception("invalid selector");
  }

  void _ensureSufficientBalance(
    WalletBase wallet,
    SwapsXyzTrade trade,
    String tokenContract,
    BigInt tokenAmount,
    BigInt nativeAmount,
  ) {
    final native = wallet.currency;
    final nativeBalance = wallet.balance[native]?.available ?? Money.zero(native);
    if (nativeBalance < Money(nativeAmount, native)) {
      throw TransactionGenerationException(S.current.tx_wrong_balance_exception(native.title));
    }

    final isNativeSource = tokenContract.isEmpty ||
        tokenContract == "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ||
        tokenContract == "0x0000000000000000000000000000000000000000";
    if (isNativeSource || tokenAmount <= BigInt.zero) {
      return;
    }

    final token = wallet.balance.keys
        .whereType<Erc20Token>()
        .where((t) => t.contractAddress.toLowerCase() == tokenContract)
        .firstOrNull;
    final tokenBalance = token != null ? wallet.balance[token]?.available : null;
    if (token == null || tokenBalance == null || tokenBalance < Money(tokenAmount, token)) {
      throw TransactionGenerationException(
        S.current.tx_wrong_balance_exception((token ?? trade.depositCurrency).title),
      );
    }
  }

  Future<PendingTransaction?> buildApprovalNeeded({
    required WalletBase wallet,
    required String spender,
    required String tokenContract,
    required BigInt requiredAmount,
    required TransactionPriority? priority,
    int? sourceTokenDecimals,
  }) {
    final erc20Token = wallet.balance.keys.whereType<Erc20Token>().firstWhere(
      (t) => t.contractAddress.toLowerCase() == tokenContract.toLowerCase(),
      orElse: () => Erc20Token(
        name: "",
        symbol: "",
        contractAddress: tokenContract,
        decimal: sourceTokenDecimals ?? 18,
        enabled: true,
      ),
    );

    return evm!.createTokenApproval(
      wallet,
      Money(requiredAmount, erc20Token),
      spender,
      priority,
      useBlinkProtection: canSupportBlinkProtection(wallet.chainId)
          ? _settingsStore.useBlinkProtection
          : false,
    );
  }

  Future<bool> _waitForApprovalUpdate({
    required WalletBase wallet,
    required String tokenContract,
    required String spender,
    required BigInt requiredAmount,
    bool waitForExactMatch = false,
  }) async {
    int attempts = 0;
    const int maxAttempts = 30; // ~60 seconds

    printV(
      "[Swaps.xyz sending flow] Starting allowance check. Target: $requiredAmount (Exact match: $waitForExactMatch)",
    );

    while (attempts < maxAttempts) {
      try {
        final currentAllowance = await evm!.getAllowance(wallet, tokenContract, spender);

        if (currentAllowance != null) {
          printV(
            "[Swaps.xyz sending flow] Current Allowance: $currentAllowance / Target: $requiredAmount",
          );

          if (waitForExactMatch) {
            // For Reset (Target 0): We need it to be exactly 0 (or less, though it can't be negative)
            if (currentAllowance <= requiredAmount) {
              printV("[Swaps.xyz sending flow] Allowance reset verified!");
              return true;
            }
          } else {
            // For Approval: We need it to be at least the required amount
            if (currentAllowance >= requiredAmount) {
              printV("[Swaps.xyz sending flow] Allowance verified!");
              return true;
            }
          }
        }
      } catch (e) {
        printV("[Swaps.xyz sending flow] Allowance check error: $e");
      }

      await Future.delayed(const Duration(seconds: 1));
      attempts++;
    }

    printV("[Swaps.xyz sending flow] Allowance check timed out.");
    return false;
  }
}

class _ApproveThenSwapTransaction with PendingTransaction {
  _ApproveThenSwapTransaction(this._firstApproval, this._send);

  final PendingTransaction _firstApproval;
  final Future<PendingTransaction> Function() _send;
  PendingTransaction? _swap;

  PendingTransaction get _current => _swap ?? _firstApproval;

  @override
  String get id => _current.id;

  @override
  Money get amount => _current.amount;

  @override
  Money get fee => _current.fee;

  @override
  String get amountFormatted => _current.amountFormatted;

  @override
  String get feeFormatted => _current.feeFormatted;

  @override
  String get feeFormattedValue => _current.feeFormattedValue;

  @override
  String get hex => _current.hex;

  @override
  String? get evmTxHashFromRawHex => _current.evmTxHashFromRawHex;

  @override
  Future<void> commit() async => _swap = await _send();

  @override
  Future<Map<String, String>> commitUR() => throw UnimplementedError();
}

class TokenPathInfo {
  TokenPathInfo({
    required this.symbol,
    required this.address,
    required this.decimals,
    required this.minAmount,
    required this.maxAmount,
  });

  factory TokenPathInfo.fromToken(
    SwapsXyzTokenInfoWithAmounts token, {
    bool dropNativeAddress = false,
  }) => TokenPathInfo(
    symbol: token.symbol.toUpperCase(),
    address: dropNativeAddress && token.isNative ? null : token.address,
    decimals: token.decimals,
    minAmount: token.minAmount,
    maxAmount: token.maxAmount,
  );

  factory TokenPathInfo.fromTokenInfo(SwapsXyzTokenInfo token) => TokenPathInfo(
    symbol: token.symbol.toUpperCase(),
    address: token.address,
    decimals: token.decimals,
    minAmount: null,
    maxAmount: null,
  );

  final String symbol;
  final String? address;
  final int? decimals;
  final String? minAmount;
  final String? maxAmount;
}
