import "dart:math";

import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/provider/oneinch/oneinch_api_schema.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_not_created_exception.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/evm_router_swap.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/utils/token_utilities.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";

class OneInchExchangeProvider extends ExchangeProvider
    implements TransactionCreationExchangeProvider {
  OneInchExchangeProvider({required SettingsStore settingsStore, super.proxyWrapper})
    : _settingsStore = settingsStore;

  final SettingsStore _settingsStore;

  static const _evmNatives = [
    CryptoCurrency.eth,
    CryptoCurrency.maticpoly,
    CryptoCurrency.baseEth,
    CryptoCurrency.arbEth,
    CryptoCurrency.bnb,
    CryptoCurrency.robEth,
  ];

  static const _apiKey = secrets.oneInchApiKey;
  static const _baseUrl = "api.1inch.com";

  static const _slippageTolerance = "1"; // 1%
  // a trade not sent within 5min is marked expired
  static const _tradeTtl = Duration(minutes: 5);

  late final _api = ProviderApi(
    proxyWrapper,
    authority: _baseUrl,
    headers: const {"Authorization": "Bearer $_apiKey"},
    errorMessage: (json) => json["description"]?.toString(),
  );

  @override
  ExchangeProviderDescription get description => ExchangeProviderDescription.oneInch;

  @override
  bool get supportsFixedRate => false;

  @override
  Future<ExchangeLimits> fetchLimits({
    required CryptoCurrency from,
    required CryptoCurrency to,
    required bool isFixedRateMode,
  }) async => ExchangeLimits(); // 1inch has no limits endpoint

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    if (request is! FloatingRateRequest) {
      throw Exception("fixed rate unsupported");
    }

    final chainId = _chainId(request.depositCurrency, request.payoutCurrency);

    final quoteResponse = await _api.send(
      OneInchQuoteRequest(
        src: _getTokenAddress(request.depositCurrency),
        dst: _getTokenAddress(request.payoutCurrency),
        amount: request.depositAmount.amount,
        chainId: chainId,
      ),
    );

    return ProviderRate(
      provider: description,
      rate: ExchangeRate.fromAmounts(
        request.depositAmount,
        Money(quoteResponse.dstAmount, request.payoutCurrency),
      ),
      limits: ExchangeLimits(),
    );
  }

  @override
  Future<Trade> createTrade({required TradeRequest request}) async {
    final chainId = _chainId(request.depositCurrency, request.payoutCurrency);

    final swapResponse = await _api.send(
      OneInchSwapRequest(
        src: _getTokenAddress(request.depositCurrency),
        dst: _getTokenAddress(request.payoutCurrency),
        amount: request.depositAmount.amount,
        from: request.refundAddress,
        origin: request.refundAddress,
        receiver: request.payoutAddress,
        chainId: chainId,
        slippage: _slippageTolerance,
        // 1inch's estimate rejects a token that still needs its approval
        disableEstimate: true,
      ),
      mapError: (e) => TradeNotCreatedException(description, description: e.message),
    );

    return RoutableTrade(
      id: _newTradeId(),
      provider: description,
      refundAddress: request.refundAddress,
      state: TradeState.created,
      createdAt: DateTime.now(),
      payoutAddress: request.payoutAddress,
      routerData: swapResponse.tx.data,
      routerValue: swapResponse.tx.value.toString(),
      fundingAddress: swapResponse.tx.to,
      depositAmount: request.depositAmount,
      payoutAmount: Money(swapResponse.dstAmount, request.payoutCurrency),
    );
  }

  @override
  Future<PendingTransaction> createTransaction(WalletBase wallet, Trade trade) {
    trade as RoutableTrade;

    final chainId = _chainId(trade.depositCurrency, trade.payoutCurrency);
    if (wallet.chainId != chainId) {
      throw BadChainIdException(
        "This 1inch swap is on chain $chainId, but the wallet is on chain ${wallet.chainId}",
      );
    }

    return createRouterSwapTransaction(
      wallet: wallet,
      depositCurrency: trade.depositCurrency,
      router: trade.fundingAddress,
      data: trade.routerData,
      value: BigInt.parse(trade.routerValue),
      tokenContract: _getTokenAddress(trade.depositCurrency),
      tokenAmount: trade.depositAmount.amount,
      priority: _settingsStore.getPriority(wallet.type, chainId: wallet.chainId),
      useBlinkProtection: canSupportBlinkProtection(wallet.chainId)
          ? _settingsStore.useBlinkProtection
          : false,
    );
  }

  @override
  Future<Trade> updateTrade(Trade trade) async {
    final txId = trade.txId;

    if (txId == null || txId.isEmpty) {
      final createdAt = trade.createdAt;
      final isStale = createdAt == null || DateTime.now().difference(createdAt) > _tradeTtl;
      return isStale ? trade.copyWith(state: TradeState.expired) : trade;
    }

    if (trade.state == TradeState.completed || trade.state == TradeState.failed) {
      return trade;
    }

    final chainId = _chainId(trade.depositCurrency, trade.payoutCurrency);
    final receipt = await _api.send(
      OneInchTransactionReceiptRequest(chainId: chainId, txHash: txId),
    );

    return trade.copyWith(
      state: switch (receipt.result?.status) {
        "0x1" => TradeState.completed,
        "0x0" => TradeState.failed,
        _ => TradeState.processing,
      },
    );
  }

  String _newTradeId() {
    final rnd = Random.secure();
    return List.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, "0")).join();
  }

  // 1inch swaps within a single evm chain
  int _chainId(CryptoCurrency deposit, CryptoCurrency payout) {
    final walletType = cryptoCurrencyOrTokenToWalletType(deposit);
    if (walletType == null ||
        walletType != cryptoCurrencyOrTokenToWalletType(payout) ||
        !isEVMCompatibleChain(walletType)) {
      throw BadCurrencyPairException("unsupported", deposit, payout);
    }

    return evm!.getChainIdByWalletType(walletType);
  }

  String _getTokenAddress(CryptoCurrency currency) {
    if (_evmNatives.contains(currency)) {
      return "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";
    }

    final knownContract = TokenUtilities.findErc20TokenForSwap(currency)?.contractAddress;

    if (knownContract == null) {
      throw BadCurrencyException("unsupported", currency);
    }

    return knownContract;
  }
}
