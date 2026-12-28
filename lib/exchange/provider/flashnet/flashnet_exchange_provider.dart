import "dart:math";

import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/exchange/exchange_exceptions.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/provider/flashnet/flashnet_api_schema.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_not_created_exception.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/utils/list_extension.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";

class FlashnetExchangeProvider extends LimitsCacheExchangeProvider
    implements TransactionRegistrationExchangeProvider {
  FlashnetExchangeProvider({super.proxyWrapper});

  static const _apiAuthority = "orchestration.flashnet.xyz";

  static const _submitPropagationRetries = 6;
  static const _submitRetryDelay = Duration(seconds: 1);
  static const _submitRetryAfterDefault = Duration(seconds: 5);
  static const _submitRetryAfterMax = Duration(seconds: 30);

  static const apiKey = secrets.flashnetClientKey;
  static const slippageBps = 50;
  static const affiliateId = "cake_wallet";

  @override
  bool get supportsExternalSend => true;

  @override
  bool get saveBeforeRegister => true;

  late final _api = ProviderApi(
    proxyWrapper,
    authority: _apiAuthority,
    headers: const {"Authorization": "Bearer $apiKey"},
    errorMessage: (json) => switch (json["error"]) {
      {"code": final Object code, "message": final Object message} => "$code: $message",
      _ => null,
    },
  );

  @override
  ExchangeProviderDescription get description => ExchangeProviderDescription.flashnet;

  @override
  bool get supportsFixedRate => true;


  @override
  Future<ExchangeLimits> fetchLimits({required CryptoCurrency from, required CryptoCurrency to, required bool isFixedRateMode}) async {
    final respData = await _api.send(
      FlashnetLimitsRequest(
        sourceAsset: _normalizeCurrency(from),
        destinationAsset: _normalizeCurrency(to),
        sourceChain: _chainFor(from),
        destinationChain: _chainFor(to),
        sourcePaymentMode: _sourcePaymentMode(from),
      ),
    );

    final routeLimits = respData.routes
        .map((item) => isFixedRateMode ? item.limits.exactOut : item.limits.exactIn)
        .where((item) => item.supported);

    if(routeLimits.isEmpty) {
      throw Exception("no routes");
    }

    final limitsCurrency = isFixedRateMode ? to : from;


    final Money? minAmount;
    final Money? maxAmount;

    final minAmounts = routeLimits
        .map((item) => item.requestAmount!.minAmountSmallest);
    if (minAmounts.any((item) => item == null)) {
      minAmount = null;
    } else {
      minAmount = minAmounts
          .map((item) => Money.safeParse(item, limitsCurrency, isBaseUnit: true))
          .min;
    }


    final maxAmounts = routeLimits
        .map((item) => item.requestAmount!.maxAmountSmallest);
    if (maxAmounts.any((item) => item == null)) {
      maxAmount = null;
    } else {
      maxAmount = maxAmounts
          .map((item) => Money.safeParse(item, limitsCurrency, isBaseUnit: true))
          .max;
    }

    return ExchangeLimits(min: minAmount, max: maxAmount);
  }

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    if (request is FixedRateRequest && _sourcePaymentMode(request.depositCurrency) != null) {
      throw Exception("fixed rate unsupported for zec");
    }

    final amount = request is FixedRateRequest ? _toWholeCents(request.amount) : request.amount;

    final respData = await _api.send(
      FlashnetEstimateRequest(
        sourceChain: _chainFor(request.depositCurrency),
        sourceAsset: _normalizeCurrency(request.depositCurrency),
        destinationChain: _chainFor(request.payoutCurrency),
        destinationAsset: _normalizeCurrency(request.payoutCurrency),
        amount: amount.toStringWithPrecision(useBaseUnit: true),
        amountMode: request is FixedRateRequest ? .exactOut : .exactIn,
        sourcePaymentMode: _sourcePaymentMode(request.depositCurrency),
        slippageBps: slippageBps,
        affiliateId: affiliateId,
      ),
    );

    final rate = switch (request) {
      FloatingRateRequest(:final depositAmount) => ExchangeRate.fromAmounts(
        depositAmount,
        Money.parse(respData.estimatedOut, request.payoutCurrency, isBaseUnit: true),
      ),
      FixedRateRequest() => ExchangeRate.fromAmounts(
        Money.parse(
          respData.requiredAmountIn ?? (throw Exception("no requiredAmountIn on exact_out estimate")),
          request.depositCurrency,
          isBaseUnit: true,
        ),
        amount,
      ),
    };

    final limits = await getLimits(
      from: request.depositCurrency,
      to: request.payoutCurrency,
      isFixedRateMode: request is FixedRateRequest,
    );

    return ProviderRate(
      provider: description,
      rate: rate,
      // exact_out limits come in the payout asset, but RatesLoaded compares every provider's
      // limits against each other in the deposit asset
      limits: switch (request) {
        FloatingRateRequest() => limits,
        FixedRateRequest() => ExchangeLimits(
          min: limits.min == null ? null : rate.convert(limits.min!),
          max: limits.max == null ? null : rate.convert(limits.max!),
        ),
      },
    );
  }


  @override
  Future<Trade> createTrade({required TradeRequest request}) async {
    final sourcePaymentMode = _sourcePaymentMode(request.depositCurrency);
    if (request.isFixedRate && sourcePaymentMode != null) {
      throw TradeNotCreatedException(description, description: "fixed rate unsupported for zec, how did you even get a quote?");
    }

    final respData = await _api.send(
      FlashnetQuoteRequest(
        sourceChain: _chainFor(request.depositCurrency),
        sourceAsset: _normalizeCurrency(request.depositCurrency),
        destinationChain: _chainFor(request.payoutCurrency),
        destinationAsset: _normalizeCurrency(request.payoutCurrency),
        amount:
        request.isFixedRate ?
        _toWholeCents(request.payoutAmount).toStringWithPrecision(useBaseUnit: true)
            : request.depositAmount.toStringWithPrecision(useBaseUnit: true),
        amountMode: request.isFixedRate ? .exactOut : .exactIn,
        sourcePaymentMode: sourcePaymentMode,
        destinationPaymentMode: _chainFor(request.payoutCurrency) == .zcash &&
                _isUnifiedAddress(request.payoutAddress)
            ? .shielded
            : null,
        recipientAddress: request.payoutInvoice ?? request.payoutAddress,
        refundAddress: request.refundInvoice ?? request.refundAddress,
        affiliateId: affiliateId,
        slippageBps: slippageBps,
        refundChain: _chainFor(request.depositCurrency),
      ),
      headers: {"X-Idempotency-Key": _idempotencyKey},
      mapError: (e) => TradeNotCreatedException(description, description: e.message),
    );

    if (sourcePaymentMode != null && !_isUnifiedAddress(respData.depositAddress)) {
      throw TradeNotCreatedException(
        description,
        description: "expected a shielded deposit address",
      );
    }

    return Trade(
      id: respData.quoteId,
      provider: description,
      state: TradeState.created,
      createdAt: DateTime.now(),
      expiredAt: respData.expiresAt,
      // exact_out prices the input as requiredAmountIn, exact_in quotes as amountIn
      depositAmount: Money.parse(
        respData.requiredAmountIn ?? respData.amountIn,
        request.depositCurrency,
        isBaseUnit: true,
      ),
      payoutAmount: Money.parse(
        respData.estimatedOut,
        request.payoutCurrency,
        isBaseUnit: true,
      ),
      fundingAddress: respData.depositAddress,
      payoutAddress: request.payoutAddress,
      refundAddress: request.refundAddress,
      extraId: respData.depositMemo,
      toAddressExtraId: request.toAddressExtraId,
      password: respData.readToken,
    );
  }

  @override
  Future<Trade> registerTransaction(Trade trade, String txHash) async {
    if (_isUnifiedAddress(trade.fundingAddress)) {
      return trade.copyWith(state: TradeState.confirming, txId: txHash);
    }

    final req = switch (_chainFor(trade.depositCurrency)) {
      FlashnetChain.bitcoin => FlashnetSubmitRequest(quoteId: trade.id, bitcoinTxid: txHash),
      FlashnetChain.spark => FlashnetSubmitRequest(quoteId: trade.id, sparkTxHash: txHash),
      FlashnetChain.lightning => FlashnetSubmitRequest(quoteId: trade.id), // not a mistake, ln requires no txid
      _ => FlashnetSubmitRequest(quoteId: trade.id, txHash: txHash),
    };

    final respData = await _getSubmitResponse(req);


    return trade.copyWith(
      state: respData.status,
      txId: txHash,
      providerId: respData.orderId,
    );
  }

  Future<FlashnetSubmitResponse> _getSubmitResponse(FlashnetSubmitRequest req) async {
    int attempt = 1;
    String idempotencyKey = _idempotencyKey;


    // /submit goes out as soon as the deposit is broadcast. until flashnet has seen it, it answers
    // 503 deposit_pending or deposit_verification_unavailable, and wants the same request with
    // the same key again after Retry-After.
    // tx_not_found is a 4xx though, and 4xx answers are cached per idempotency key, so that one
    // needs a fresh key every attempt
    while (true) {
      try {
        return await _api.send(req, headers: {"X-Idempotency-Key": idempotencyKey});
      } on ProviderHttpException catch (e) {
        final Duration delay;
        switch (e) {
          case ProviderHttpException(
            statusCode: 503,
            json: {"error": {"code": "deposit_pending" || "deposit_verification_unavailable"}},
          ):
            delay = _retryAfter(e);
          case ProviderHttpException(json: {"error": {"code": "tx_not_found"}}):
            delay = _submitRetryDelay * attempt;
            idempotencyKey = _idempotencyKey;
          default:
            rethrow;
        }

        attempt++;
        if (attempt > _submitPropagationRetries) {
          throw Exception("max submit retries exceeded");
        }
        await Future<void>.delayed(delay);
      }
    }
  }

  Duration _retryAfter(ProviderHttpException e) => switch (int.tryParse(e.headers["retry-after"] ?? "")) {
    final seconds? => Duration(seconds: seconds.clamp(0, _submitRetryAfterMax.inSeconds)),
    null => _submitRetryAfterDefault,
  };

  Money _toWholeCents(Money amount) {
    final currency = amount.currency as CryptoCurrency;
    if (!isTrustedStablecoin(currency) || currency.decimals <= 2) {
      return amount;
    }

    final cent = BigInt.from(10).pow(currency.decimals - 2);
    final baseUnits = BigInt.parse(amount.toStringWithPrecision(useBaseUnit: true));
    return Money((baseUnits + cent - BigInt.one) ~/ cent * cent, currency);
  }

  @override
  Future<Trade> updateTrade(Trade trade) async {
    final isShielded = _isUnifiedAddress(trade.fundingAddress);
    final respData = await _api.send(
      FlashnetStatusRequest(
        quoteId: trade.id,
        readToken: trade.password,
        includeShieldedFunding: isShielded ? true : null,
      ),
      mapError: (e) => switch (e.statusCode) {
        404 || 403 => TradeNotFoundException(trade.id, provider: description, description: e.message),
        _ => null,
      },
    );
    final order = respData.order;
    final isExpired = respData.fundingStatus == FlashnetFundingStatus.recoveryRequired &&
        (respData.fundingDetails?.expiredUnpaid ?? false) &&
        (trade.txId ?? "").isEmpty;
    final fundingState = isExpired ? TradeState.expired : respData.fundingStatus?.toState;

    if (order == null) {
      return trade.copyWith(
        state: fundingState,
        isRefund: respData.fundingStatus == FlashnetFundingStatus.refunded,
      );
    }

    return trade.copyWith(
      providerId: order.id,
      state: order.status == TradeState.failed ? fundingState ?? order.status : order.status,
      isRefund: order.refundTxHash != null ||
          respData.fundingStatus == FlashnetFundingStatus.refunded,
      txId: order.sourceTxHash,
      outputTransaction: order.destinationTxHash,
      fundingAddress: isShielded ? null : order.depositAddress,
      payoutAddress: order.destinationAddress,
      depositAmount: order.amountIn == null
          ? null
          : Money.parse(order.amountIn!, trade.depositCurrency, isBaseUnit: true),
      payoutAmount: order.amountOut == null
          ? null
          : Money.parse(order.amountOut!, trade.payoutCurrency, isBaseUnit: true),
    );
  }


  FlashnetPaymentMode? _sourcePaymentMode(CryptoCurrency from) =>
      _chainFor(from) == .zcash ? .shielded : null;

  bool _isUnifiedAddress(String address) => address.toLowerCase().startsWith("u1");

  String get _idempotencyKey {
    final rnd = Random.secure();

    return List.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, "0")).join();
  }

  String _normalizeCurrency(CryptoCurrency currency) => switch (currency.title.toUpperCase()) {
    "USDC.E" => "USDC.e",
    "USDE" => "USDe",
    "CBBTC" => "cbBTC",
    "TBTC" => "tBTC",
    final title => title,
  };

  FlashnetChain _chainFor(CryptoCurrency currency) => currency.tag != null
      ? _normalizeTag(currency.tag!)
      : _normalizeTitleToChain(currency.title);

  FlashnetChain _normalizeTag(String tag) => switch (tag.toUpperCase()) {
    "ETH" => FlashnetChain.ethereum,
    "BSC" => FlashnetChain.bsc,
    "POL" => FlashnetChain.polygon,
    "ARB" => FlashnetChain.arbitrum,
    "BASE" => FlashnetChain.base,
    "AVAXC" => FlashnetChain.avalanche,
    "SOL" => FlashnetChain.solana,
    "TRX" => FlashnetChain.tron,
    "LN" => FlashnetChain.lightning,
    "ZEC" => FlashnetChain.zcash,
    _ => throw Exception("unsupported chain"),
  };

  FlashnetChain _normalizeTitleToChain(String title) => switch (title.toUpperCase()) {
    "BTC" => FlashnetChain.bitcoin,
    "ETH" => FlashnetChain.ethereum,
    "LTC" => FlashnetChain.litecoin,
    "XMR" => FlashnetChain.monero,
    "ZEC" => FlashnetChain.zcash,
    "XRP" => FlashnetChain.xrp,
    "TON" => FlashnetChain.ton,
    "SOL" => FlashnetChain.solana,
    "TRX" => FlashnetChain.tron,
    _ => throw Exception("unsupported chain"),
  };

}
