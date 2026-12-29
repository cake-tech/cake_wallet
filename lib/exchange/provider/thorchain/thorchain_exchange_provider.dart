import "dart:convert";

import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/core/utilities.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_exceptions.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/provider/thorchain/thorchain_api_schema.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/pending_token_swap.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:web3dart/crypto.dart" show bytesToHex;
import "package:web3dart/web3dart.dart" show ContractAbi, EthereumAddress;

typedef _ThorChainPair = ({ThorChainProvider provider, ThorChainToken from, ThorChainToken to});
typedef _ThorChainQuote = ({ThorChainProvider provider, ThorChainRoute route});

class ThorChainExchangeProvider extends ExchangeProvider
    implements
        TransactionCreationExchangeProvider,
        PreBroadcastCheckExchangeProvider,
        TransactionRegistrationExchangeProvider {
  ThorChainExchangeProvider({required SettingsStore settingsStore, super.proxyWrapper})
      : _settingsStore = settingsStore;

  final SettingsStore _settingsStore;

  static const _baseUrl = "api.thorchain.org";
  static const _apiKey = secrets.thorChainApiKey;

  static const _slippage = 3.0;
  static const _maxOpReturnBytes = 80;
  static const _nativeAsset = "0x0000000000000000000000000000000000000000";

  static const _supportedProviders = <ThorChainProvider>{.thorchain, .mayachain};

  static const _utxoCurrencies = <CryptoCurrency>[.btc, .ltc, .bch, .doge];
  static const _evmCurrencies = <CryptoCurrency>[.eth, .baseEth, .bnb, .arbEth];
  static const _evmTokenTags = <String>{"ETH", "BASE", "BSC", "ARB"};
  static const _ethereumUsdt = "0xdac17f958d2ee523a2206206994597c13d831ec7";

  static final _affiliates = <ThorChainProvider, (String, int?)>{
        .thorchain: (
    secrets.thorChainAffiliate,
    int.tryParse(secrets.thorChainAffiliateFee.toString()),
    ),
        .mayachain: (
    secrets.mayaChainAffiliate,
    int.tryParse(secrets.mayaChainAffiliateFee.toString()),
    ),
  };

  static final _depositWithExpiry = ContractAbi.fromJson(
    '[{"name":"depositWithExpiry","type":"function","stateMutability":"payable",'
        '"inputs":[{"name":"vault","type":"address"},{"name":"asset","type":"address"},'
        '{"name":"amount","type":"uint256"},{"name":"memo","type":"string"},'
        '{"name":"expiration","type":"uint256"}],"outputs":[]}]',
    "THORChainRouter",
  ).functions.first;

  static Future<Map<ThorChainProvider, List<ThorChainToken>>>? _tokens;

  late final _api = ProviderApi(
    proxyWrapper,
    authority: _baseUrl,
    headers: {"Accept": "application/json", "x-api-key": _apiKey},
    errorMessage: ThorChainErrorResponse.messageOf,
  );

  late final _nodeApi = ProviderApi(proxyWrapper, authority: "gateway.liquify.com");

  @override
  ExchangeProviderDescription get description => ExchangeProviderDescription.thorChain;

  @override
  bool get supportsFixedRate => false;

  @override
  bool get supportsExternalSend => false;

  @override
  bool get saveBeforeRegister => false;

  @override
  Future<ExchangeLimits> fetchLimits({
    required CryptoCurrency from,
    required CryptoCurrency to,
    required bool isFixedRateMode,
  }) async {
    if ((await _quotablePairs(from, to)).isEmpty) {
      throw BadCurrencyPairException("THORChain API has no provider for $from to $to", from, to);
    }

    return ExchangeLimits();
  }

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    if (request is! FloatingRateRequest) {
      throw RateNotFoundException(
        request.depositCurrency,
        request.payoutCurrency,
        provider: description,
        description: "fixed rate unsupported",
      );
    }

    final (:route, provider: _) = await _fetchBestRoute(
      depositAmount: request.depositAmount,
      payoutCurrency: request.payoutCurrency,
      dry: true,
    );

    return ProviderRate(
      provider: description,
      rate: ExchangeRate.fromAmounts(
        request.depositAmount,
        Money.safeParse(route.expectedBuyAmount, request.payoutCurrency),
      ),
      limits: ExchangeLimits(),
    );
  }

  @override
  Future<Trade> createTrade({required TradeRequest request}) async {
    if (request.isFixedRate) {
      throw const TradeExecutionException("THORChain doesn't support fixed rate");
    }

    if (request.payoutAddress.startsWith("ltcmweb")) {
      throw const TradeExecutionException("THORChain can't pay out to MWEB addresses");
    }

    final isToken = _isEvmToken(request.depositCurrency);
    final isEvm = isToken || _evmCurrencies.contains(request.depositCurrency);
    final isUtxo = _utxoCurrencies.contains(request.depositCurrency);
    final (:provider, :route) = await _fetchBestRoute(
      depositAmount: request.depositAmount,
      payoutCurrency: request.payoutCurrency,
      dry: false,
      destinationAddress: request.payoutAddress,
      // a refund address makes the memo longer than OP_RETURN allows, utxo refunds go to the sender
      refundAddress: isUtxo ? null : request.refundAddress,
    );

    final memo = route.memo ?? "";
    final inboundAddress = route.inboundAddress ?? "";

    if (memo.isEmpty || inboundAddress.isEmpty) {
      throw ExchangeProviderResponseException(
        "${provider.title} quote has no memo or inbound address",
      );
    }

    final payoutAmount = Money.safeParse(route.expectedBuyAmount, request.payoutCurrency);

    if (!isEvm) {
      if (isUtxo && utf8.encode(memo).length > _maxOpReturnBytes) {
        throw TradeExecutionException("${provider.title} memo doesn't fit in OP_RETURN");
      }

      return Trade(
        // the deposit tx hash, set in registerTransaction
        id: "",
        provider: description,
        providerId: provider.id,
        providerName: provider.title,
        state: TradeState.created,
        createdAt: DateTime.now(),
        expiredAt: route.expiration,
        depositAmount: request.depositAmount,
        payoutAmount: payoutAmount,
        fundingAddress: inboundAddress,
        payoutAddress: request.payoutAddress,
        refundAddress: request.refundAddress,
        memo: memo,
      );
    }

    final router = route.targetAddress ?? "";
    final expiration = route.expiration;

    if (router.isEmpty || expiration == null) {
      throw ExchangeProviderResponseException(
        "${provider.title} quote has no router or expiration",
      );
    }

    final asset = isToken
        ? (await _findPair(provider, request.depositCurrency, request.payoutCurrency))?.from.address
        : _nativeAsset;

    if (asset == null || asset.isEmpty) {
      throw ExchangeProviderResponseException("${provider.title} has no address for this token");
    }

    final value = request.depositAmount.amount;
    final data = _depositWithExpiry.encodeCall([
      EthereumAddress.fromHex(inboundAddress),
      EthereumAddress.fromHex(asset),
      value,
      memo,
      BigInt.from(expiration.millisecondsSinceEpoch ~/ 1000),
    ]);

    return RoutableTrade(
      // the deposit tx hash, set in registerTransaction
      id: "",
      provider: description,
      providerId: provider.id,
      providerName: provider.title,
      state: TradeState.created,
      createdAt: DateTime.now(),
      expiredAt: expiration,
      depositAmount: request.depositAmount,
      payoutAmount: payoutAmount,
      fundingAddress: router,
      payoutAddress: request.payoutAddress,
      refundAddress: request.refundAddress,
      memo: memo,
      router: router,
      routerData: bytesToHex(data, include0x: true),
      routerValue: isToken ? "0" : value.toString(),
    );
  }

  @override
  Future<PendingTransaction?> createTransaction(WalletBase wallet, Trade trade) async {
    if (trade is RoutableTrade && _isEvmToken(trade.depositCurrency)) {
      return _createTokenTransaction(wallet, trade);
    }

    if (wallet.currency != trade.depositCurrency) {
      throw TransactionGenerationException(
        "THORChain deposit doesn't match the ${wallet.currency.title} wallet",
      );
    }

    if (trade is RoutableTrade) {
      return _createRouterTransaction(wallet, trade);
    }

    if (!_utxoCurrencies.contains(trade.depositCurrency)) {
      throw TransactionGenerationException(
        "THORChain deposits from ${trade.depositCurrency} aren't supported yet",
      );
    }

    if ((trade.memo ?? "").isEmpty) {
      throw const TransactionGenerationException("THORChain deposit needs a memo");
    }

    // the litecoin and bitcoin cash hardware wallet flows drop the memo
    if (wallet.isHardwareWallet) {
      throw TransactionGenerationException(
        "THORChain deposits aren't supported on ${wallet.currency.title} hardware wallets",
      );
    }

    return null;
  }

  Future<PendingTransaction> _createRouterTransaction(
      WalletBase wallet,
      RoutableTrade trade, {
        String? tokenAddress,
        BigInt? tokenAmount,
      }) async {
    final transaction = await evm!.createRawCallDataTransaction(
      wallet,
      trade.fundingAddress,
      trade.routerData,
      Money(BigInt.parse(trade.routerValue), wallet.currency),
      _settingsStore.getPriority(wallet.type, chainId: wallet.chainId),
      sourceTokenAddress: tokenAddress,
      sourceTokenAmount: tokenAmount,
      useBlinkProtection: _useBlinkProtection(wallet),
    );

    // the wallet falls back to a zero fee when the router call fails the gas estimation
    if (transaction.fee.isZero) {
      throw const TransactionGenerationException("THORChain deposit would fail, please try again");
    }

    return transaction;
  }

  Future<PendingTransaction> _createTokenTransaction(WalletBase wallet, RoutableTrade trade) async {
    if (evm!.getChainIdByTag(trade.depositCurrency.tag ?? "") != wallet.chainId) {
      throw TransactionGenerationException(
        "THORChain deposit doesn't match the ${wallet.currency.title} wallet",
      );
    }

    if (wallet.isHardwareWallet) {
      throw const TransactionGenerationException(
        "THORChain token deposits aren't supported on hardware wallets",
      );
    }

    final pair = await _findPair(
      ThorChainProviderId.fromId(trade.providerId),
      trade.depositCurrency,
      trade.payoutCurrency,
    );
    final tokenAddress = (pair?.from.address ?? "").toLowerCase();
    final token = wallet.balance.keys.whereType<Erc20Token>().firstWhereOrNull(
          (item) => item.contractAddress.toLowerCase() == tokenAddress,
    );

    if (token == null) {
      throw TransactionGenerationException(
        "${trade.depositCurrency.title} isn't enabled in this wallet",
      );
    }

    final amount = Money.safeParse(trade.depositAmount.toString(), token);
    final balance = wallet.balance[token]?.available;

    if (amount.amount != trade.depositAmount.amount) {
      throw TransactionGenerationException("${token.title} decimals don't match the wallet");
    }

    if (balance == null || balance < amount) {
      throw TransactionGenerationException("Not enough ${token.title}");
    }

    final router = trade.fundingAddress;
    final allowance = await evm!.getAllowance(wallet, tokenAddress, router);

    if (allowance == null) {
      throw TransactionGenerationException("Couldn't check the ${token.title} allowance");
    }

    Future<PendingTransaction> createDeposit() => _createRouterTransaction(
      wallet,
      trade,
      tokenAddress: tokenAddress,
      tokenAmount: amount.amount,
    );

    if (allowance >= amount.amount) {
      return createDeposit();
    }

    Future<PendingTransaction> createApproval(BigInt value) => evm!.createTokenApproval(
      wallet,
      Money(value, token),
      router,
      _settingsStore.getPriority(wallet.type, chainId: wallet.chainId),
      useBlinkProtection: _useBlinkProtection(wallet),
    );

    // USDT on Ethereum only accepts a new allowance when the old one is zero
    final needsReset =
        wallet.chainId == 1 && tokenAddress == _ethereumUsdt && allowance > BigInt.zero;
    final approval = await createApproval(needsReset ? BigInt.zero : amount.amount);

    if (approval.fee.isZero) {
      throw TransactionGenerationException("Couldn't estimate the ${token.title} approval fee");
    }

    // the deposit can't be estimated before the approval, it costs up to 3 times as much
    final estimatedFee = Money(
      approval.fee.amount * BigInt.from(needsReset ? 5 : 4),
      wallet.currency,
    );
    final nativeBalance = wallet.balance[wallet.currency]?.available;

    if (nativeBalance == null || nativeBalance < estimatedFee) {
      throw TransactionGenerationException("Not enough ${wallet.currency.title} for network fees");
    }

    return PendingTokenSwap(
      approval: approval,
      amount: amount,
      estimatedFee: estimatedFee,
      send: () async {
        await approval.commit();

        if (needsReset) {
          await _waitForAllowance(wallet, tokenAddress, router, (value) => value == BigInt.zero);
          await (await createApproval(amount.amount)).commit();
        }

        await _waitForAllowance(wallet, tokenAddress, router, (value) => value >= amount.amount);
        await checkBeforeBroadcast(trade);

        final deposit = await createDeposit();
        await deposit.commit();
        return deposit;
      },
    );
  }

  Future<void> _waitForAllowance(
      WalletBase wallet,
      String tokenAddress,
      String router,
      bool Function(BigInt allowance) isReady,
      ) async {
    for (var attempt = 0; attempt < 60; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));

      if (await evm!.getAllowance(wallet, tokenAddress, router) case final allowance?
      when isReady(allowance)) {
        return;
      }
    }

    throw const TransactionGenerationException(
      "Token approval wasn't confirmed in time, nothing was swapped. Please try again",
    );
  }

  bool _useBlinkProtection(WalletBase wallet) =>
      canSupportBlinkProtection(wallet.chainId) && _settingsStore.useBlinkProtection;

  bool _isEvmToken(CryptoCurrency currency) =>
      !_evmCurrencies.contains(currency) && _evmTokenTags.contains(currency.tag);

  @override
  Future<void> checkBeforeBroadcast(Trade trade) async {
    final expiredAt = trade.expiredAt;
    if (expiredAt != null && expiredAt.difference(DateTime.now()) < const Duration(minutes: 1)) {
      throw const TradeExecutionException("THORChain quote expired, please create a new swap");
    }

    final provider = ThorChainProviderId.fromId(trade.providerId);
    final pair = await _findPair(provider, trade.depositCurrency, trade.payoutCurrency);
    if (pair == null) {
      throw TradeExecutionException("${provider.title} no longer supports this pair");
    }

    final route = await _fetchRoute(pair: pair, depositAmount: trade.depositAmount, dry: true);
    final expected = Money.safeParse(route.expectedBuyAmount, trade.payoutCurrency);
    if (expected.amount * BigInt.from(100) < trade.payoutAmount.amount * BigInt.from(97)) {
      throw const TradeExecutionException("The rate has changed, please create a new swap");
    }
  }

  @override
  Future<Trade> registerTransaction(Trade trade, String txHash) async =>
      trade.copyWith(id: txHash, txId: txHash);

  @override
  Future<Trade> updateTrade(Trade trade) async {
    final provider = ThorChainProviderId.fromId(trade.providerId);
    final pair = await _findPair(provider, trade.depositCurrency, trade.payoutCurrency);

    if (pair == null) {
      throw BadCurrencyPairException(
        "${provider.title} no longer lists ${trade.depositCurrency} to ${trade.payoutCurrency}",
        trade.depositCurrency,
        trade.payoutCurrency,
      );
    }

    final data = await _api.send(
      ThorChainTrackRequest(
        provider: provider,
        hash: trade.txId ?? trade.id,
        chainId: pair.from.chainId,
        fromAsset: pair.from.identifier,
        fromAmount: trade.depositAmount.toString(),
        toAsset: pair.to.identifier,
        toAmount: trade.payoutAmount.toString(),
        toAddress: trade.payoutAddress,
      ),
      mapError: (e) => ExchangeProviderResponseCodeException(e.message, e.statusCode),
    );

    final isFinal = switch (data.status) {
          .completed || .refunded || .failed => true,
      _ => false,
    };

    if (!isFinal && provider == .thorchain) {
      if (await _fetchNodeStatus(trade) case final updated?) {
        return updated;
      }
    }

    final isCompleted = data.status == .completed;
    final toAmount = data.toAmount;

    return trade.copyWith(
      state: data.status.toState,
      isRefund: data.status == .refunded,
      outputTransaction: isCompleted ? data.legs.lastOrNull?.hash : null,
      payoutAmount: isCompleted && toAmount != null
          ? Money.safeParse(toAmount, trade.payoutCurrency)
          : null,
    );
  }

  Future<Trade?> _fetchNodeStatus(Trade trade) async {
    String normalize(String? address) => (address ?? "").toLowerCase().split(":").last;

    try {
      final hash = (trade.txId ?? trade.id).replaceFirst("0x", "").toUpperCase();
      final status = await _nodeApi.send(ThorNodeTxStatusRequest(hash: hash));

      for (final tx in status.outTxs) {
        final memo = tx.memo ?? "";

        if (memo.startsWith("REFUND:")) {
          return trade.copyWith(state: TradeState.refunded, isRefund: true);
        }

        if (memo.startsWith("OUT:") && normalize(tx.toAddress) == normalize(trade.payoutAddress)) {
          final amount = int.tryParse(tx.coins.firstOrNull?.amount ?? "");

          return trade.copyWith(
            state: TradeState.success,
            outputTransaction: tx.id,
            payoutAmount: amount == null
                ? null
                : Money.safeParse((amount / 100000000).toStringAsFixed(8), trade.payoutCurrency),
          );
        }
      }
    } catch (e) {
      printV("THORNode status failed: $e");
    }

    return null;
  }

  Future<_ThorChainQuote> _fetchBestRoute({
    required Money depositAmount,
    required CryptoCurrency payoutCurrency,
    required bool dry,
    String? destinationAddress,
    String? refundAddress,
  }) async {
    final depositCurrency = depositAmount.currency as CryptoCurrency;
    final pairs = await _quotablePairs(depositCurrency, payoutCurrency);

    if (pairs.isEmpty) {
      throw BadCurrencyPairException(
        "THORChain API has no provider for $depositCurrency to $payoutCurrency",
        depositCurrency,
        payoutCurrency,
      );
    }

    final errors = <Object>[];
    final quotes = (await Future.wait(
      pairs.map((pair) async {
        try {
          final route = await _fetchRoute(
            pair: pair,
            depositAmount: depositAmount,
            dry: dry,
            destinationAddress: destinationAddress,
            refundAddress: refundAddress,
          );
          return (provider: pair.provider, route: route);
        } catch (e) {
          printV("${pair.provider.title} quote failed: $e");
          errors.add(e);
          return null;
        }
      }),
    )).nonNulls.toList();

    if (quotes.isEmpty) {
      throw errors.first;
    }

    Money buyAmount(_ThorChainQuote quote) =>
        Money.safeParse(quote.route.expectedBuyAmount, payoutCurrency);

    return quotes.reduce((best, next) => buyAmount(next) > buyAmount(best) ? next : best);
  }

  Future<ThorChainRoute> _fetchRoute({
    required _ThorChainPair pair,
    required Money depositAmount,
    required bool dry,
    String? destinationAddress,
    String? refundAddress,
  }) async {
    final (affiliate, affiliateFee) = _affiliates[pair.provider] ?? ("", null);
    final hasAffiliate = affiliate.isNotEmpty && affiliateFee != null && affiliateFee > 0;

    final response = await _api.send(
      ThorChainQuoteRequest(
        sellAsset: pair.from.identifier,
        buyAsset: pair.to.identifier,
        sellAmount: depositAmount.toString(),
        slippage: _slippage,
        dry: dry,
        providers: [pair.provider],
        destinationAddress: destinationAddress,
        refundAddress: refundAddress,
        affiliate: hasAffiliate ? affiliate : null,
        affiliateFee: hasAffiliate ? affiliateFee : null,
      ),
      mapError: (e) => ExchangeProviderResponseCodeException(e.message, e.statusCode),
    );

    final route = response.routes.firstOrNull;
    if (route == null) {
      final error = response.providerErrors.firstOrNull;
      throw ExchangeProviderResponseException(
        error?.message ?? error?.error ?? response.error ?? "No ${pair.provider.title} route found",
      );
    }

    return route;
  }

  Future<List<_ThorChainPair>> _quotablePairs(CryptoCurrency from, CryptoCurrency to) async {
    if (!_utxoCurrencies.contains(from) && !_evmCurrencies.contains(from) && !_isEvmToken(from)) {
      return const [];
    }

    final tokens = await _getTokens();

    return [
      for (final provider in tokens.keys)
        if (await _findPair(provider, from, to) case final pair?) pair,
    ];
  }

  Future<_ThorChainPair?> _findPair(
      ThorChainProvider provider,
      CryptoCurrency from,
      CryptoCurrency to,
      ) async {
    final tokens = (await _getTokens())[provider] ?? const [];

    return switch ((_findToken(from, tokens), _findToken(to, tokens))) {
      (final fromToken?, final toToken?) => (provider: provider, from: fromToken, to: toToken),
      _ => null,
    };
  }

  Future<Map<ThorChainProvider, List<ThorChainToken>>> _getTokens() async {
    try {
      return await (_tokens ??= _loadTokens());
    } catch (_) {
      _tokens = null;
      rethrow;
    }
  }

  Future<Map<ThorChainProvider, List<ThorChainToken>>> _loadTokens() async {
    final providers = (await _api.send(
      const ThorChainProvidersRequest(),
      mapError: (e) => ExchangeProviderResponseCodeException(e.message, e.statusCode),
    )).map((info) => info.provider).where(_supportedProviders.contains).toSet();

    final loaded = await Future.wait(
      providers.map((provider) async {
        try {
          final response = await _api.send(
            ThorChainTokensRequest(provider: provider),
            mapError: (e) => ExchangeProviderResponseCodeException(e.message, e.statusCode),
          );
          return MapEntry(provider, response.tokens);
        } catch (e) {
          printV("${provider.title} tokens failed: $e");
          return null;
        }
      }),
    );

    final tokens = Map.fromEntries(loaded.nonNulls);

    if (tokens.isEmpty) {
      throw const ExchangeProviderResponseException(
        "THORChain API returned no supported providers",
      );
    }

    // retry the missing providers on the next request
    if (tokens.length != providers.length) {
      _tokens = null;
    }

    return tokens;
  }

  ThorChainToken? _findToken(CryptoCurrency currency, List<ThorChainToken> tokens) {
    final chain = _chainFor(currency);
    final contractAddress = currency is Erc20Token ? currency.contractAddress.toLowerCase() : null;

    return tokens.firstWhereOrNull(
          (token) =>
      token.identifier.startsWith("$chain.") &&
          token.ticker.toUpperCase() == currency.title.toUpperCase() &&
          (contractAddress == null || token.address?.toLowerCase() == contractAddress),
    );
  }

  String _chainFor(CryptoCurrency currency) => switch (currency.tag ?? currency.title) {
    "TRX" => "TRON",
    "AVAXC" => "AVAX",
    "RUNE" => "THOR",
    "CACAO" => "MAYA",
    final chain => chain.toUpperCase(),
  };
}