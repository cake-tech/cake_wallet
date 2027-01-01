import "dart:async";
import "dart:convert";

import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_api_schema.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_currency_mapper.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_max_amount.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_route_settings.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/evm_approval.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:cake_wallet/new-ui/services/transaction_service.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/solana/solana.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/send/output.dart";
import "package:collection/collection.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_control_wallet.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/unspent_transaction_output.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:meta/meta.dart";

class _PegarouteException extends CakeException {
  _PegarouteException(super.message);
}

const _refreshQuoteMessage =
    "Pegaroute could not build the exact quoted amount. Refresh the quote and try again.";

const _defaultPegarouteBaseUrl = "https://api.pegaroute.com";
const _pegarouteBaseUrlFromEnv = String.fromEnvironment("PEGAROUTE_API_BASE_URL");

@visibleForTesting
Uri parsePegarouteBaseUrl([String override = _pegarouteBaseUrlFromEnv]) {
  final raw = override.trim();
  final uri = Uri.tryParse(raw.isEmpty ? _defaultPegarouteBaseUrl : raw);
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != "https" && uri.scheme != "http") ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != "/")) {
    throw ArgumentError("Invalid Pegaroute API base URL");
  }
  return uri;
}

class PegarouteTrade extends RoutableTrade {
  PegarouteTrade({
    required this.execution,
    required super.state,
    required super.depositAmount,
    required super.payoutAmount,
    required super.id,
    required super.provider,
    required super.fundingAddress,
    required super.payoutAddress,
    required super.refundAddress,
    required super.routerData,
    required super.routerValue,
    this.errorMessage,
    super.router,
    super.createdAt,
    super.expiredAt,
    super.extraId,
    super.outputTransaction,
    super.walletId,
    super.toAddressExtraId,
    super.password,
    super.providerId,
    super.providerName,
    super.memo,
    super.txId,
    super.isRefund,
    this.isExternalSend = false,
  }) : super();

  final PegarouteSwapExecution execution;
  final String? errorMessage;
  final bool isExternalSend;
  String? signature;
}

class _SelectedQuote {
  const _SelectedQuote({
    required this.quoteId,
    required this.route,
    required this.fromAsset,
    required this.toAsset,
    required this.sourceEvmChainId,
    required this.privateMode,
    required this.requestedAmount,
    this.senderAddress,
    this.refundAddress,
    this.limitMin,
    this.limitMax,
  });

  final String quoteId;
  final PegarouteQuoteRoute route;
  final PegarouteAsset fromAsset;
  final PegarouteAsset toAsset;
  final int? sourceEvmChainId;
  final String? privateMode;
  final String requestedAmount;
  final String? senderAddress;
  final String? refundAddress;
  final Money? limitMin;
  final Money? limitMax;
}

class _QuoteRequestBranch {
  const _QuoteRequestBranch({
    required this.providers,
    required this.senderAddress,
    required this.refundAddress,
  });

  final List<String> providers;
  final String? senderAddress;
  final String? refundAddress;
}

class PegarouteExchangeProvider extends LimitsCacheExchangeProvider
    implements TransactionCreationExchangeProvider, TransactionRegistrationExchangeProvider {
  PegarouteExchangeProvider({
    required ExchangeProviderDescription description,
    required Set<String> routeProviders,
    Set<String>? enabledRouteProviders,
    this.settingsStore,
    this.isHardwareWallet,
    this.transactionService,
    this.appStore,
    this.fiatConversionStore,
    super.proxyWrapper,
    @visibleForTesting List<Duration>? registrationRetryDelays,
    @visibleForTesting String? apiKey,
  }) : _description = description,
       _apiKey = (apiKey ?? secrets.pegarouteApiKey).trim(),
       routeProviders = Set.unmodifiable(routeProviders),
       enabledRouteProviders = Set<String>.from(enabledRouteProviders ?? routeProviders),
       _registrationRetryDelays = registrationRetryDelays ?? _defaultRegistrationRetryDelays;

  static const decentralisedRouteProviders = {
    "instaswap",
    "thorchain",
    "maya",
    "squid",
    "openocean",
  };

  static const cexRouteProviders = {"swapspace"};

  static const _defaultRegistrationRetryDelays = [
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];

  static const _requoteErrorCodes = {"PROVIDER_CHANGED", "QUOTE_MISMATCH", "QUOTE_EXPIRED"};

  static const _noRoutePrecedence = [
    "AMOUNT_TOO_LOW",
    "INVALID_ADDRESS",
    "INVALID_AMOUNT",
    "AMOUNT_PRECISION_EXCEEDED",
    "DESTINATION_MEMO_UNSUPPORTED",
    "SWAP_DIRECTION_UNSUPPORTED",
    "FUNDING_TYPE_UNSUPPORTED",
    "USER_IP_REQUIRED",
    "MEMO_TOO_LONG",
    "CHAIN_DISABLED",
    "TRANSFER_LIMIT_EXCEEDED",
    "CHAIN_HALTED",
    "RATE_LIMITED",
    "PROVIDER_TIMEOUT",
    "PROVIDER_UNAVAILABLE",
    "PROVIDER_CONFIGURATION_ERROR",
  ];

  static const _catalogTtl = Duration(minutes: 10);

  static const _fixedRateRouteProviders = {"openocean", "thorchain", "maya", "swapspace"};
  static const _catalogRouteProviders = {
    "instaswap",
    "maya",
    "openocean",
    "squid",
    "swapspace",
    "thorchain",
  };
  static const _utxoMemoChains = {"BTC", "LTC", "BCH", "DOGE"};
  static const _maxMemoBytes = 80;
  static const _accountMemoMaxBytes = {"SOL": 250, "TRON": 250};
  static final _hexBytesPattern = RegExp(r"^(0x|0X)?([0-9A-Fa-f]{2})+$");

  static final Uri _baseUri = parsePegarouteBaseUrl();

  static String get _baseAuthority =>
      _baseUri.hasPort ? "${_baseUri.host}:${_baseUri.port}" : _baseUri.host;

  final ExchangeProviderDescription _description;
  final String _apiKey;
  final Set<String> routeProviders;

  /// Provider toggles change this set from the settings store.
  Set<String> enabledRouteProviders;

  final SettingsStore? settingsStore;
  final bool Function()? isHardwareWallet;
  final TransactionService? transactionService;
  final AppStore? appStore;
  final FiatConversionStore? fiatConversionStore;

  final List<Duration> _registrationRetryDelays;
  final _mapper = const PegarouteCurrencyMapper();
  final Map<RateRequest, _SelectedQuote> _quotes = {};

  List<PegarouteChain>? _chains;
  DateTime? _chainsFetchedAt;
  final Map<String, ({List<PegarouteToken> tokens, DateTime fetchedAt})> _tokens = {};

  DateTime? _rateLimitedUntil;

  @override
  ExchangeProviderDescription get description => _description;

  @override
  bool get supportsFixedRate => true;

  @override
  bool get supportsExternalSend => true;

  @override
  bool get saveBeforeRegister => true;

  @override
  bool get supportsOnionAddress => false;

  @override
  bool supportsConfidentialMode(ConfidentialMode mode) =>
      _description == ExchangeProviderDescription.pegaroute || mode != ConfidentialMode.zk;

  String? get _userIp =>
      _description == ExchangeProviderDescription.pegarouteCex ? "infer" : null;

  late final _api = ProviderApi(
    proxyWrapper,
    authority: _baseAuthority,
    scheme: _baseUri.scheme == "http" ? "http" : "https",
    headers: {"X-API-Key": _apiKey},
    errorMessage: PegarouteErrorResponse.messageOf,
  );

  @override
  Future<ExchangeLimits> fetchLimits({
    required CryptoCurrency from,
    required CryptoCurrency to,
    required bool isFixedRateMode,
  }) async {
    _syncSettings();
    final selection = await _fetchQuote(
      from: from,
      to: to,
      amount: "1",
      swapDirection: isFixedRateMode ? "EXACT_OUTPUT" : null,
      privateMode: settingsStore?.confidentialMode.queryValue,
    );
    final min = selection.route.minAmount;
    return ExchangeLimits(
      min: min == null ? null : _parseRouteAmount(min, from, roundUp: true),
    );
  }

  ({WalletBase wallet, SettingsStore? settings})? _walletContext() {
    try {
      final store = appStore ?? getIt.get<AppStore>();
      final wallet = store.wallet;
      if (wallet == null) {
        return null;
      }
      return (wallet: wallet, settings: settingsStore ?? store.settingsStore);
    } catch (_) {
      return null;
    }
  }

  String? _walletSenderAddress(CryptoCurrency depositCurrency) {
    try {
      final context = _walletContext();
      if (context == null) {
        return null;
      }
      final walletChain = _mapper.chainKeyFor(context.wallet.currency);
      if (walletChain == null || walletChain != _mapper.chainKeyFor(depositCurrency)) {
        return null;
      }
      final address = context.wallet.walletAddresses.addressForExchange.trim();
      if (address.isEmpty || !_isValidAddress(address, walletChain)) {
        return null;
      }
      return address;
    } catch (_) {
      return null;
    }
  }

  Money? _availableBalance(WalletBase wallet, CryptoCurrency currency) {
    try {
      for (final entry in wallet.balance.entries) {
        if (!currency.isSameAsset(entry.key) || entry.key.decimals != currency.decimals) {
          continue;
        }
        final available = entry.value.available;
        final availableCurrency = available.currency;
        if (availableCurrency is! CryptoCurrency ||
            availableCurrency.decimals != currency.decimals ||
            !availableCurrency.isSameAsset(currency)) {
          return null;
        }
        return available;
      }
    } catch (_) {}
    return null;
  }

  TransactionPriority? _priorityFor(WalletBase wallet, SettingsStore? settings) {
    try {
      return settings?.getPriority(wallet.type, chainId: wallet.chainId);
    } catch (_) {
      return null;
    }
  }

  Money? _parseRouteAmount(
    String value,
    CryptoCurrency currency, {
    bool roundUp = false,
  }) {
    final match = RegExp(r"^(\d+)(?:\.(\d*))?$|^\.(\d+)$").firstMatch(value.trim());
    if (match == null) {
      return null;
    }
    final whole = match.group(1) ?? "0";
    final fraction = match.group(2) ?? match.group(3) ?? "";
    final decimals = currency.decimals;
    final kept = fraction.length > decimals ? fraction.substring(0, decimals) : fraction;
    var units = BigInt.parse(whole) * BigInt.from(10).pow(decimals);
    if (kept.isNotEmpty) {
      units += BigInt.parse(kept.padRight(decimals, "0"));
    }
    if (roundUp &&
        fraction.length > decimals &&
        RegExp(r"[1-9]").hasMatch(fraction.substring(decimals))) {
      units += BigInt.one;
    }
    return Money(units, currency);
  }

  Future<Money> _effectiveAmount(Money requested) async {
    final context = _walletContext();
    if (context == null) {
      return requested;
    }
    final currency = requested.currency;
    if (currency is! CryptoCurrency) {
      return requested;
    }
    final balance = _availableBalance(context.wallet, currency);
    if (balance == null) {
      return requested;
    }
    final conservativeFeeBound = balance.amount * BigInt.from(5) ~/ BigInt.from(100);
    if (requested.amount + conservativeFeeBound <= balance.amount) {
      return requested;
    }
    try {
      final max = await pegarouteMaxAmount(
        context.wallet,
        balance,
        _priorityFor(context.wallet, context.settings),
        customFeeRate: context.settings?.customBitcoinFeeRate,
      );
      return requested > max ? max : requested;
    } on StateError catch (e) {
      throw _PegarouteException("${e.message}. $_refreshQuoteMessage");
    }
  }

  String _fixedUnfundableMessage(CryptoCurrency currency) =>
      "Pegaroute route requires more ${currency.title} than this wallet can fund. "
      "Refresh the quote and try again.";

  /// A Bitcoin-family wallet can still list a coin it already spent: its per-address updates only add
  /// coins. Refresh the list before relying on it. Returns whether it changed.
  Future<bool> _refreshSourceCoins(CryptoCurrency currency) async {
    final wallet = _walletContext()?.wallet;
    if (wallet is! CoinControlWallet ||
        pegarouteMaxFamily(currency) != PegarouteMaxFamily.utxoNative ||
        !currency.isSameAsset(wallet.currency)) {
      return false;
    }
    final before = {for (final coin in wallet.unspents) coin.id};
    await wallet.refreshUnspents();
    final after = {for (final coin in wallet.unspents) coin.id};
    return before.length != after.length || !before.containsAll(after);
  }

  Future<void> _requireInputFundable(Money input) async {
    final context = _walletContext();
    if (context == null) {
      return;
    }
    final currency = input.currency;
    if (currency is! CryptoCurrency) {
      return;
    }
    final balance = _availableBalance(context.wallet, currency);
    if (balance == null) {
      return;
    }
    final family = pegarouteMaxFamily(currency);
    if (family == PegarouteMaxFamily.token) {
      if (input.amount > balance.amount) {
        throw _PegarouteException(_fixedUnfundableMessage(currency));
      }
      return;
    }
    if (family == PegarouteMaxFamily.none) {
      if (input.amount >= balance.amount) {
        throw _PegarouteException(_fixedUnfundableMessage(currency));
      }
      final priority = _priorityFor(context.wallet, context.settings);
      if (priority == null) {
        return;
      }
      try {
        final fee = await context.wallet.calculateEstimatedFee(priority, input.amount.toInt());
        if (fee > 0 && input.amount + BigInt.from(fee) > balance.amount) {
          throw _PegarouteException(_fixedUnfundableMessage(currency));
        }
      } on _PegarouteException {
        rethrow;
      } catch (_) {}
      return;
    }
    try {
      final max = await pegarouteMaxAmount(
        context.wallet,
        balance,
        _priorityFor(context.wallet, context.settings),
        customFeeRate: context.settings?.customBitcoinFeeRate,
      );
      if (input.amount > max.amount) {
        throw _PegarouteException(_fixedUnfundableMessage(currency));
      }
    } on StateError catch (e) {
      throw _PegarouteException("${e.message}. ${_fixedUnfundableMessage(currency)}");
    }
  }

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    final isFixedRate = request is FixedRateRequest;
    final isExternalSend = request.isExternalSend;
    final refundAddress = request.refundAddress?.trim() ?? "";
    if (isExternalSend && refundAddress.isEmpty) {
      throw _PegarouteException("Pegaroute DEPOSIT requires a refund address");
    }

    _syncSettings();
    final String amount;
    if (isFixedRate) {
      amount = request.payoutAmount.toString();
    } else {
      final floating = request as FloatingRateRequest;
      final effective = request.isSwapAll && !isExternalSend
          ? await _effectiveAmount(floating.depositAmount)
          : floating.depositAmount;
      amount = effective.toString();
    }
    final selection = await _fetchQuote(
      from: request.depositCurrency,
      to: request.payoutCurrency,
      amount: amount,
      swapDirection: isFixedRate ? "EXACT_OUTPUT" : null,
      senderAddress: isExternalSend ? null : _walletSenderAddress(request.depositCurrency),
      refundAddress: isExternalSend ? refundAddress : null,
      fundingType: isExternalSend ? "DEPOSIT" : "WALLET",
      privateMode: request.confidentialMode.queryValue,
      allowFundedBtcSender: !isExternalSend,
      allowLimitRequote: !isFixedRate,
    );
    _quotes[request] = selection;

    final input = Money.tryParse(selection.route.inputAmount, request.depositCurrency);
    final output = isFixedRate
        ? request.payoutAmount
        : _parseRouteAmount(selection.route.expectedOutput, request.payoutCurrency);
    if (input == null || input.amount <= BigInt.zero || output == null) {
      throw _PegarouteException("Pegaroute returned an invalid quote amount");
    }

    final min = selection.route.minAmount;
    var limitMin = selection.limitMin;
    final routeMin = min == null
        ? null
        : _parseRouteAmount(min, request.depositCurrency, roundUp: true);
    if (routeMin != null && (limitMin == null || routeMin > limitMin)) {
      limitMin = routeMin;
    }
    return ProviderRate(
      provider: description,
      rate: ExchangeRate.fromAmounts(input, output),
      limits: ExchangeLimits(
        min: limitMin,
        max: selection.limitMax,
      ),
    );
  }

  @override
  Future<Trade> createTrade({required TradeRequest request}) async {
    final isFixedRate = request.isFixedRate;
    final isExternalSend = request.isExternalSend;
    final refundAddress = request.refundAddress.trim();
    if (isExternalSend && refundAddress.isEmpty) {
      throw _PegarouteException("Pegaroute DEPOSIT requires a refund address");
    }

    _syncSettings();
    final coinsChanged = !isExternalSend && await _refreshSourceCoins(request.depositCurrency);
    final String amount;
    if (isFixedRate) {
      amount = request.payoutAmount.toString();
    } else if (request.isSwapAll && !isExternalSend) {
      amount = (await _effectiveAmount(request.depositAmount)).toString();
    } else {
      if (!isExternalSend) {
        await _requireInputFundable(request.depositAmount);
      }
      amount = request.depositAmount.toString();
    }
    final resolvedSender = isExternalSend ? null : _walletSenderAddress(request.depositCurrency);
    final senderAddress = isExternalSend ? null : (resolvedSender ?? request.refundAddress);
    final customRefundAddress = !isExternalSend &&
            resolvedSender != null &&
            refundAddress.isNotEmpty &&
            refundAddress != resolvedSender
        ? refundAddress
        : null;
    final rateRequest = request.rateRequest;
    _SelectedQuote? selection = _quotes.remove(rateRequest);
    if (customRefundAddress != null ||
        coinsChanged ||
        (selection != null && selection.requestedAmount != amount)) {
      selection = null;
    }
    var retried = false;

    while (true) {
      selection ??= await _fetchQuoteForTrade(
        request,
        amount: amount,
        swapDirection: isFixedRate ? "EXACT_OUTPUT" : null,
      );
      if (isFixedRate && !isExternalSend) {
        final routeInput = Money.tryParse(selection.route.inputAmount, request.depositCurrency);
        if (routeInput == null || routeInput.amount <= BigInt.zero) {
          throw _PegarouteException("Pegaroute returned an invalid route input amount");
        }
        await _requireInputFundable(routeInput);
      }
      try {
        final response = await _send(
          PegarouteSwapRequest(
            fromChain: selection.fromAsset.chain,
            fromToken: selection.fromAsset.token,
            toChain: selection.toAsset.chain,
            toToken: selection.toAsset.token,
            amount: amount,
            destinationAddress: request.payoutAddress,
            senderAddress: selection.senderAddress ?? senderAddress,
            refundAddress: selection.refundAddress,
            fundingType: isExternalSend ? "DEPOSIT" : "WALLET",
            swapDirection: isFixedRate ? "EXACT_OUTPUT" : null,
            quoteId: selection.quoteId,
            routeProvider: selection.route.provider,
            destinationMemo: request.toAddressExtraId,
            privateMode: selection.privateMode,
            userIp: _userIp,
          ),
        );
        return _tradeFromSwap(request, selection, response);
      } on ProviderHttpException catch (e) {
        if (!retried && _requoteErrorCodes.contains(_errorCode(e))) {
          retried = true;
          selection = null;
          continue;
        }
        rethrow;
      }
    }
  }

  @override
  Future<PendingTransaction?> createTransaction(
    WalletBase wallet,
    Trade trade, {
    CoinSelection coinSelection = const AllCoinSelection(),
  }) async {
    if (trade is! PegarouteTrade) {
      throw _PegarouteException("Pegaroute execution shape is not supported");
    }
    if (trade.isExternalSend) {
      throw _PegarouteException("Pegaroute external sends do not create transactions");
    }
    final execution = trade.execution;
    if (execution.family == "solana" && execution.mode == "serialized-tx") {
      return _buildSolanaSerializedTransaction(wallet, trade, execution);
    }
    if (execution.family == "utxo" && execution.mode == "serialized-tx") {
      return _buildBtcSerializedTransaction(wallet, trade, execution, coinSelection);
    }
    if (execution.family == "utxo" &&
        execution.mode == "payment-with-memo" &&
        execution.memo != null) {
      return _buildUtxoMemoTransaction(wallet, trade, execution, coinSelection);
    }
    if (execution.mode == "deposit-transfer" &&
        execution.memo != null &&
        (execution.family == "solana" || execution.family == "tron")) {
      final isSolana = execution.family == "solana";
      return _buildAccountMemoTransaction(
        wallet,
        trade,
        execution,
        coinSelection,
        chain: isSolana ? "SOL" : "TRON",
        nativeSource: trade.depositCurrency ==
            (isSolana ? CryptoCurrency.sol : CryptoCurrency.trx),
      );
    }
    if (execution.family == "evm" && execution.mode == "contract-call") {
      if (wallet.isHardwareWallet) {
        throw _PegarouteException("Pegaroute contract calls are not supported on hardware wallets");
      }
      final signature = execution.signature;
      if (signature != null) {
        var signed = await wallet.signMessage(signature.message);
        if (!signed.startsWith("0x")) {
          signed = "0x$signed";
        }
        if (!RegExp(r"^0x[0-9a-fA-F]{130}$").hasMatch(signed)) {
          throw _PegarouteException("Pegaroute signature is not a valid 65-byte hex signature");
        }
        trade.signature = signed;
      }
      return _buildEvmContractCall(wallet, trade);
    }
    if (!_isPlainDeposit(execution)) {
      throw _PegarouteException("Pegaroute execution shape is not supported");
    }
    final to = execution.to?.trim() ?? "";
    if (to.isEmpty) {
      throw _PegarouteException("Pegaroute execution has no recipient address");
    }
    return _buildExactDepositTransaction(
      wallet: wallet,
      trade: trade,
      coinSelection: coinSelection,
      address: to,
    );
  }

  Future<PendingTransaction> _buildSolanaSerializedTransaction(
    WalletBase wallet,
    PegarouteTrade trade,
    PegarouteSwapExecution execution,
  ) async {
    if (wallet.isHardwareWallet || (isHardwareWallet?.call() ?? false)) {
      throw _PegarouteException(
        "Pegaroute Solana serialized transactions are not supported on hardware wallets",
      );
    }
    final serialized = execution.serializedTransaction;
    if (serialized == null || serialized.isEmpty) {
      throw _PegarouteException("Pegaroute Solana transaction is empty");
    }
    final List<int> bytes;
    try {
      bytes = base64.decode(serialized);
    } on FormatException {
      throw _PegarouteException("Pegaroute Solana transaction is not valid base64");
    }
    final destinationAddress = (execution.to?.trim().isNotEmpty ?? false)
        ? execution.to!.trim()
        : trade.payoutAddress;
    try {
      return await solana!.signAndPrepareSerializedTransaction(
        wallet,
        bytes,
        amount: trade.depositAmount,
        destinationAddress: destinationAddress,
      );
    } on _PegarouteException {
      rethrow;
    } catch (_) {
      throw _PegarouteException(_refreshQuoteMessage);
    }
  }

  Future<PendingTransaction> _buildBtcSerializedTransaction(
    WalletBase wallet,
    PegarouteTrade trade,
    PegarouteSwapExecution execution,
    CoinSelection coinSelection,
  ) async {
    if (wallet.isHardwareWallet || (isHardwareWallet?.call() ?? false)) {
      throw _PegarouteException(
        "Pegaroute Bitcoin PSBT transactions are not supported on hardware wallets",
      );
    }
    final serialized = execution.serializedTransaction;
    if (serialized == null || serialized.isEmpty) {
      throw _PegarouteException("Pegaroute Bitcoin transaction is empty");
    }
    final to = execution.to?.trim() ?? "";
    final expectedAddress = to.isEmpty ? null : to;
    try {
      return await bitcoin!.signAndPrepareExternalPsbt(
        wallet,
        serialized,
        expectedAmount: trade.depositAmount,
        expectedAddress: expectedAddress,
        coinSelection: coinSelection,
      );
    } on _PegarouteException {
      rethrow;
    } catch (error) {
      printV("Pegaroute Bitcoin PSBT rejected: $error");
      throw _PegarouteException(_refreshQuoteMessage);
    }
  }

  Future<PendingTransaction> _buildUtxoMemoTransaction(
    WalletBase wallet,
    PegarouteTrade trade,
    PegarouteSwapExecution execution,
    CoinSelection coinSelection,
  ) {
    final chain = _utxoChain(trade.depositCurrency);
    if (chain == null) {
      throw _PegarouteException("Pegaroute execution has an unsupported memo");
    }
    _validateUtxoMemo(
      execution.memo,
      chain: chain,
      hardwareWallet: wallet.isHardwareWallet,
      depositCurrency: trade.depositCurrency,
      payoutCurrency: trade.payoutCurrency,
    );
    final to = execution.to?.trim() ?? "";
    if (to.isEmpty) {
      throw _PegarouteException("Pegaroute execution has no recipient address");
    }
    if (chain == "LTC" && to.toLowerCase().startsWith("ltcmweb")) {
      throw _PegarouteException("Pegaroute does not support Litecoin MWEB");
    }
    _validateRecipient(to, chain);
    return _buildExactDepositTransaction(
      wallet: wallet,
      trade: trade,
      coinSelection: coinSelection,
      address: to,
      memo: _memoForBuilder(execution.memo!),
    );
  }

  Future<PendingTransaction> _buildAccountMemoTransaction(
    WalletBase wallet,
    PegarouteTrade trade,
    PegarouteSwapExecution execution,
    CoinSelection coinSelection, {
    required String chain,
    required bool nativeSource,
  }) {
    _validateAccountMemo(
      execution.memo,
      chain: chain,
      hardwareWallet: wallet.isHardwareWallet || (isHardwareWallet?.call() ?? false),
      nativeSource: nativeSource,
    );
    _requireAmount(execution.amount, trade.depositAmount);
    final to = execution.to?.trim() ?? "";
    if (to.isEmpty) {
      throw _PegarouteException("Pegaroute execution has no recipient address");
    }
    _validateRecipient(to, chain);
    return _buildExactDepositTransaction(
      wallet: wallet,
      trade: trade,
      coinSelection: coinSelection,
      address: to,
      memo: execution.memo,
    );
  }

  Future<PendingTransaction> _buildExactDepositTransaction({
    required WalletBase wallet,
    required PegarouteTrade trade,
    required CoinSelection coinSelection,
    required String address,
    String? memo,
  }) async {
    final service = transactionService ?? getIt.get<TransactionService>();
    final store = appStore ?? getIt.get<AppStore>();
    final fiat = fiatConversionStore ?? getIt.get<FiatConversionStore>();
    final output = Output(wallet, store, fiat, () => trade.depositCurrency)
      ..address = address
      ..sendAll = false
      ..cryptoAmount = trade.depositAmount.toString()
      ..memo = memo ?? "";
    try {
      return await service.createTransaction(
        [output],
        coinTypeToSpendFrom: UnspentCoinType.nonMweb,
        coinSelection: coinSelection,
      );
    } on _PegarouteException {
      rethrow;
    } catch (_) {
      throw _PegarouteException(_refreshQuoteMessage);
    }
  }

  Future<PendingTransaction> _buildEvmContractCall(WalletBase wallet, PegarouteTrade trade) async {
    final execution = trade.execution;
    final store = settingsStore;
    final priority = store?.getPriority(wallet.type, chainId: wallet.chainId);
    final useBlinkProtection = store != null && canSupportBlinkProtection(wallet.chainId)
        ? store.useBlinkProtection
        : false;

    // Cake estimates the gas itself and adds a margin, so execution.gasLimit is not used.
    Future<PendingTransaction> buildSwap() =>
        evm!.createRawCallDataTransaction(
          wallet,
          execution.to!,
          execution.data!,
          Money(execution.value?.baseUnits ?? BigInt.zero, wallet.currency),
          priority,
          useBlinkProtection: useBlinkProtection,
        );

    final approval = execution.approval;
    try {
      if (approval == null) {
        return await buildSwap();
      }
      return await buildApproveThenSwap(
        wallet: wallet,
        spender: approval.spender,
        tokenContract: approval.tokenAddress,
        requiredAmount: approval.amount.baseUnits,
        sourceTokenDecimals: trade.depositCurrency.decimals,
        priority: priority,
        useBlinkProtection: useBlinkProtection,
        buildSwap: buildSwap,
      );
    } on _PegarouteException {
      rethrow;
    } catch (_) {
      throw _PegarouteException(_refreshQuoteMessage);
    }
  }

  @override
  Future<Trade> registerTransaction(Trade trade, String txHash) async {
    if (trade is PegarouteTrade && trade.isExternalSend) {
      throw _PegarouteException("Pegaroute external sends are not registered");
    }
    _requireApiKey();
    var attempt = 0;
    while (true) {
      try {
        final signature = trade is PegarouteTrade ? trade.signature : null;
        final response = await _send(
          PegarouteTxHashRequest(id: trade.id, txHash: txHash, signature: signature),
        );
        final state = response.recorded
            ? TradeState.confirming
            : _stateForInternalStatus(response.status);
        return trade.copyWith(txId: response.txHash, state: state);
      } catch (e) {
        if (!_isRetryableRegistrationError(e) || attempt >= _registrationRetryDelays.length) {
          rethrow;
        }
        printV("pegaroute registration failed, retrying");
        await Future<void>.delayed(_registrationRetryDelays[attempt++]);
      }
    }
  }

  @override
  Future<Trade> updateTrade(Trade trade) async {
    final status = await _send(PegarouteSwapStatusRequest(id: trade.id));
    final state = _stateFor(status);
    final outputAmount = status.output?.amount;
    final payoutAmount = outputAmount == null || outputAmount.isEmpty
        ? trade.payoutAmount
        : _parseRouteAmount(outputAmount, trade.payoutCurrency) ?? trade.payoutAmount;

    if (trade is PegarouteTrade) {
      return PegarouteTrade(
        execution: trade.execution,
        errorMessage: status.error?.userMessage ?? trade.errorMessage,
        state: state,
        depositAmount: trade.depositAmount,
        payoutAmount: payoutAmount,
        id: trade.id,
        provider: trade.provider,
        fundingAddress: trade.fundingAddress,
        payoutAddress: trade.payoutAddress,
        refundAddress: trade.refundAddress,
        routerData: trade.routerData,
        routerValue: trade.routerValue,
        router: trade.router,
        createdAt: trade.createdAt,
        expiredAt: trade.expiredAt,
        extraId: trade.extraId,
        outputTransaction: status.output?.txHash ?? trade.outputTransaction,
        walletId: trade.walletId,
        toAddressExtraId: trade.toAddressExtraId,
        password: trade.password,
        providerId: trade.providerId,
        providerName: trade.providerName,
        memo: trade.memo,
        txId: status.input?.txHash ?? trade.txId,
        isRefund: _isRefund(status, state),
        isExternalSend: trade.isExternalSend,
      );
    }

    return trade.copyWith(
      state: state,
      payoutAmount: payoutAmount,
      outputTransaction: status.output?.txHash ?? trade.outputTransaction,
      txId: status.input?.txHash ?? trade.txId,
      isRefund: _isRefund(status, state),
    );
  }

  Future<_SelectedQuote> _fetchQuoteForTrade(
    TradeRequest request, {
    String? amount,
    String? swapDirection,
  }) {
    final isExternalSend = request.isExternalSend;
    final refundAddress = request.refundAddress.trim();
    if (isExternalSend && refundAddress.isEmpty) {
      throw _PegarouteException("Pegaroute DEPOSIT requires a refund address");
    }
    final resolvedSender = isExternalSend ? null : _walletSenderAddress(request.depositCurrency);
    final senderAddress = isExternalSend
        ? null
        : (resolvedSender ??
            (request.refundAddress.trim().isEmpty ? null : request.refundAddress));
    final customRefundAddress = !isExternalSend &&
            resolvedSender != null &&
            refundAddress.isNotEmpty &&
            refundAddress != resolvedSender
        ? refundAddress
        : null;
    return _fetchQuote(
      from: request.depositCurrency,
      to: request.payoutCurrency,
      amount: amount ?? (request.isFixedRate ? request.payoutAmount.toString() : request.depositAmount.toString()),
      swapDirection: swapDirection ?? (request.isFixedRate ? "EXACT_OUTPUT" : null),
      senderAddress: senderAddress,
      refundAddress: isExternalSend ? refundAddress : customRefundAddress,
      fundingType: isExternalSend ? "DEPOSIT" : "WALLET",
      destinationAddress: request.payoutAddress.trim().isEmpty ? null : request.payoutAddress,
      destinationMemo: request.toAddressExtraId,
      privateMode: request.confidentialMode.queryValue,
      allowFundedBtcSender: !isExternalSend,
    );
  }

  static final _squidP2wpkhSenderPattern = RegExp(r"^(bc|bcrt)1q[0-9a-z]{38}$");
  static final _squidP2trSenderPattern = RegExp(r"^(bc|bcrt)1p[0-9a-z]{58}$");

  static bool _isSupportedSquidBtcSenderAddress(String address) =>
      _squidP2wpkhSenderPattern.hasMatch(address) || _squidP2trSenderPattern.hasMatch(address);

  Future<({bool applicable, String? address})> _fundedBtcSender(String amount) async {
    final context = _walletContext();
    if (context == null) {
      return (applicable: false, address: null);
    }
    final wallet = context.wallet;
    if (wallet.currency != CryptoCurrency.btc || wallet is! CoinControlWallet) {
      return (applicable: false, address: null);
    }
    final target = Money.tryParse(amount, CryptoCurrency.btc);
    if (target == null || target.amount <= BigInt.zero) {
      return (applicable: false, address: null);
    }
    try {
      final priority =
          _priorityFor(wallet, context.settings) ?? bitcoin?.getMediumTransactionPriority();
      if (priority == null) {
        printV("Pegaroute funded Bitcoin sender lookup failed: fee priority unavailable");
        return (applicable: true, address: null);
      }
      final spendable = await wallet.spendableCoins(coinType: UnspentCoinType.any);
      final frozen = await wallet.frozenIds();
      final frozenAddresses = <String>{
        for (final coin in wallet.unspents)
          if (frozen.contains(coin.id)) coin.address,
      };
      final coinsByAddress = <String, List<Unspent>>{};
      for (final coin in spendable) {
        if (coin.isSilentPayment || frozenAddresses.contains(coin.address)) {
          continue;
        }
        if (!_isSupportedSquidBtcSenderAddress(coin.address)) {
          continue;
        }
        coinsByAddress.putIfAbsent(coin.address, () => []).add(coin);
      }
      if (coinsByAddress.isEmpty) {
        return (applicable: true, address: null);
      }
      final customFeeRate = context.settings?.customBitcoinFeeRate;
      final confirmed = await _bestFundedBtcSender(
        coinsByAddress,
        wallet: wallet,
        priority: priority,
        customFeeRate: customFeeRate,
        target: target,
        confirmedOnly: true,
      );
      if (confirmed != null) {
        return (applicable: true, address: confirmed);
      }
      final all = await _bestFundedBtcSender(
        coinsByAddress,
        wallet: wallet,
        priority: priority,
        customFeeRate: customFeeRate,
        target: target,
        confirmedOnly: false,
      );
      return (applicable: true, address: all);
    } catch (error) {
      printV("Pegaroute funded Bitcoin sender lookup failed: $error");
      return (applicable: true, address: null);
    }
  }

  Future<String?> _bestFundedBtcSender(
    Map<String, List<Unspent>> coinsByAddress, {
    required CoinControlWallet wallet,
    required TransactionPriority priority,
    required int? customFeeRate,
    required Money target,
    required bool confirmedOnly,
  }) async {
    String? bestAddress;
    Money? bestAmount;
    for (final entry in coinsByAddress.entries) {
      final coins = confirmedOnly
          ? entry.value.where((coin) => (coin.confirmations ?? 0) > 0).toList()
          : entry.value;
      if (coins.isEmpty) {
        continue;
      }
      final estimate = await wallet.estimateSendAllAmount(
        priority: priority,
        selection: SpecificCoinSelection(coins.map((coin) => coin.id)),
        coinType: UnspentCoinType.any,
        customFeeRate: customFeeRate,
      );
      final currency = estimate.currency;
      if (currency is! CryptoCurrency ||
          currency.decimals != CryptoCurrency.btc.decimals ||
          !currency.isSameAsset(CryptoCurrency.btc)) {
        continue;
      }
      if (estimate.amount < target.amount) {
        continue;
      }
      final isBetter = bestAmount == null ||
          estimate.amount > bestAmount.amount ||
          (estimate.amount == bestAmount.amount &&
              (bestAddress == null || entry.key.compareTo(bestAddress) < 0));
      if (isBetter) {
        bestAddress = entry.key;
        bestAmount = estimate;
      }
    }
    return bestAddress;
  }

  Future<_SelectedQuote> _fetchQuote({
    required CryptoCurrency from,
    required CryptoCurrency to,
    required String amount,
    String? swapDirection,
    String? senderAddress,
    String? refundAddress,
    String fundingType = "WALLET",
    String? destinationAddress,
    String? destinationMemo,
    String? privateMode,
    bool allowFundedBtcSender = false,
    bool allowLimitRequote = false,
  }) async {
    if (from == CryptoCurrency.ltcmweb || to == CryptoCurrency.ltcmweb) {
      throw _PegarouteException("Pegaroute does not support Litecoin MWEB");
    }
    final isFixedRate = swapDirection == "EXACT_OUTPUT";
    final candidateProviders = _candidateProviders(isFixedRate: isFixedRate);
    if (candidateProviders.isEmpty) {
      throw _PegarouteException("No Pegaroute route for ${from.title} to ${to.title}");
    }
    final chains = await _getChains();
    final fromAsset = await _resolveAsset(from, chains);
    final toAsset = await _resolveAsset(to, chains);

    Future<List<_QuoteRequestBranch>> buildBranches(String quoteAmount) async {
      final allProviders = candidateProviders.toList()..sort();
      final others = allProviders.where((provider) => provider != "squid").toList();
      final single = _QuoteRequestBranch(
        providers: allProviders,
        senderAddress: senderAddress,
        refundAddress: refundAddress,
      );
      final otherBranch = _QuoteRequestBranch(
        providers: others,
        senderAddress: senderAddress,
        refundAddress: refundAddress,
      );
      if (!allowFundedBtcSender ||
          isFixedRate ||
          fundingType != "WALLET" ||
          from != CryptoCurrency.btc ||
          !candidateProviders.contains("squid") ||
          (refundAddress != null && refundAddress.trim().isNotEmpty)) {
        return [single];
      }
      final funded = await _fundedBtcSender(quoteAmount);
      if (!funded.applicable) {
        return [single];
      }
      final fundedAddress = funded.address;
      if (fundedAddress == null) {
        if (others.isEmpty) {
          throw _PegarouteException(
            "Squid needs one Bitcoin address that holds the full amount plus the network fee",
          );
        }
        return [otherBranch];
      }
      if (fundedAddress == senderAddress) {
        return [single];
      }
      // Squid checks the balance of the one sender address and rejects a separate
      // refund address, while the other providers refund to the sender.
      final squidBranch = _QuoteRequestBranch(
        providers: const ["squid"],
        senderAddress: fundedAddress,
        refundAddress: null,
      );
      if (others.isEmpty) {
        return [squidBranch];
      }
      return [squidBranch, otherBranch];
    }

    Future<PegarouteQuoteResponse> sendQuoteBranch(
      _QuoteRequestBranch branch,
      String quoteAmount,
    ) async {
      try {
        return await _send(
          PegarouteQuoteRequest(
            fromChain: fromAsset.chain,
            fromToken: fromAsset.token,
            toChain: toAsset.chain,
            toToken: toAsset.token,
            amount: quoteAmount,
            destinationAddress: destinationAddress,
            senderAddress: branch.senderAddress,
            refundAddress: branch.refundAddress,
            fundingType: fundingType,
            swapDirection: swapDirection,
            destinationMemo: destinationMemo,
            privateMode: privateMode,
            providers: branch.providers,
            userIp: _userIp,
          ),
        );
      } on ProviderHttpException catch (e) {
        final quote = _quoteFromPromotedError(e);
        if (quote != null) {
          return quote;
        }
        rethrow;
      }
    }

    Future<
      List<({PegarouteQuoteResponse response, String? senderAddress, String? refundAddress})>
    > requestQuoteBatch(String quoteAmount) async {
      final branches = await buildBranches(quoteAmount);
      Future<({
        _QuoteRequestBranch branch,
        PegarouteQuoteResponse? response,
        Object? error,
        StackTrace? stackTrace,
      })> sendBranchAttempt(_QuoteRequestBranch branch) async {
        try {
          final response = await sendQuoteBranch(branch, quoteAmount);
          return (branch: branch, response: response, error: null, stackTrace: null);
        } catch (error, stackTrace) {
          return (branch: branch, response: null, error: error, stackTrace: stackTrace);
        }
      }

      final attempts = await Future.wait(branches.map(sendBranchAttempt));
      final results = <({
        PegarouteQuoteResponse response,
        String? senderAddress,
        String? refundAddress,
      })>[];
      for (final attempt in attempts) {
        final response = attempt.response;
        if (response != null) {
          results.add(
            (
              response: response,
              senderAddress: attempt.branch.senderAddress,
              refundAddress: attempt.branch.refundAddress,
            ),
          );
        }
      }
      if (results.isEmpty) {
        final firstFailure = attempts.firstWhere((attempt) => attempt.error != null);
        Error.throwWithStackTrace(
          firstFailure.error!,
          firstFailure.stackTrace ?? StackTrace.current,
        );
      }
      return results;
    }

    List<
      ({
        PegarouteQuoteRoute route,
        String quoteId,
        String? senderAddress,
        String? refundAddress,
      })
    >
    candidatesFor(
      List<({
        PegarouteQuoteResponse response,
        String? senderAddress,
        String? refundAddress,
      })>
      results,
    ) => [
      for (final result in results)
        for (final route in result.response.routes)
          if (_isCandidateProvider(route.provider, isFixedRate: isFixedRate))
            (
              route: route,
              quoteId: result.response.quoteId,
              senderAddress: result.senderAddress,
              refundAddress: result.refundAddress,
            ),
    ];

    final results = await requestQuoteBatch(amount);
    final warnings = [for (final result in results) ...result.response.warnings];
    final candidates = candidatesFor(results);
    if (candidates.isEmpty) {
      if (allowLimitRequote && !isFixedRate) {
        final limit = _limitFromWarnings(
          warnings,
          sourceAsset: fromAsset,
          depositCurrency: from,
        );
        if (limit != null) {
          final requoteAmount = limit.min ?? limit.max!;
          try {
            final requote = await requestQuoteBatch(requoteAmount.toString());
            final requoteCandidates = candidatesFor(requote);
            if (requoteCandidates.isNotEmpty) {
              return _selectQuote(
                candidates: requoteCandidates,
                chains: chains,
                from: from,
                to: to,
                fromAsset: fromAsset,
                toAsset: toAsset,
                isFixedRate: false,
                privateMode: privateMode,
                requestedAmount: requoteAmount.toString(),
                limitMin: limit.min,
                limitMax: limit.max,
              );
            }
          } catch (_) {
            // Fall through to the no-route error from the original quote.
          }
        }
      }
      final onlyRequestWarnings =
          warnings.isNotEmpty &&
          warnings.every((warning) =>
              warning.code == "FUNDING_TYPE_UNSUPPORTED" ||
              warning.code == "SWAP_DIRECTION_UNSUPPORTED");
      final noRawRoutes = results.every((result) => result.response.routes.isEmpty);
      if (!onlyRequestWarnings &&
          privateMode != null &&
          (noRawRoutes ||
              warnings.any((warning) =>
                  warning.code == "UNSUPPORTED_PAIR" &&
                  warning.message.toLowerCase().contains("private")))) {
        throw _PegarouteException("No private route for this pair");
      }
      if (!onlyRequestWarnings) {
        final warningMessage =
            _noRouteWarningMessage(warnings, isFixedRate: isFixedRate);
        if (warningMessage != null) {
          throw _PegarouteException(warningMessage);
        }
      }
      throw _PegarouteException("No Pegaroute route for ${from.title} to ${to.title}");
    }

    return _selectQuote(
      candidates: candidates,
      chains: chains,
      from: from,
      to: to,
      fromAsset: fromAsset,
      toAsset: toAsset,
      isFixedRate: isFixedRate,
      privateMode: privateMode,
      requestedAmount: amount,
    );
  }

  _SelectedQuote _selectQuote({
    required List<({
      PegarouteQuoteRoute route,
      String quoteId,
      String? senderAddress,
      String? refundAddress,
    })> candidates,
    required List<PegarouteChain> chains,
    required CryptoCurrency from,
    required CryptoCurrency to,
    required PegarouteAsset fromAsset,
    required PegarouteAsset toAsset,
    required bool isFixedRate,
    required String? privateMode,
    required String requestedAmount,
    Money? limitMin,
    Money? limitMax,
  }) {
    final routes = candidates.map((candidate) => candidate.route).toList();
    final route = isFixedRate
        ? _bestFixedRoute(routes, from, to)
        : _bestRoute(routes, to);
    final selected = candidates.firstWhere((candidate) => identical(candidate.route, route));
    final sourceChainId = chains
        .where((chain) => chain.id.toUpperCase() == fromAsset.chain.toUpperCase())
        .firstOrNull
        ?.chainId;
    return _SelectedQuote(
      quoteId: selected.quoteId,
      senderAddress: selected.senderAddress,
      refundAddress: selected.refundAddress,
      route: route,
      fromAsset: fromAsset,
      toAsset: toAsset,
      sourceEvmChainId: sourceChainId,
      privateMode: privateMode,
      requestedAmount: requestedAmount,
      limitMin: limitMin,
      limitMax: limitMax,
    );
  }

  ({Money? min, Money? max})? _limitFromWarnings(
    List<PegarouteRouteWarning> warnings, {
    required PegarouteAsset sourceAsset,
    required CryptoCurrency depositCurrency,
  }) {
    Money? smallestMin;
    Money? largestMax;
    for (final warning in warnings) {
      if (!_isCandidateProvider(warning.provider, isFixedRate: false)) {
        continue;
      }
      final details = warning.details;
      if (details == null || details.token != sourceAsset.token) {
        continue;
      }
      if (warning.code == "AMOUNT_TOO_LOW" && details.minAmount != null) {
        final min = _parseRouteAmount(details.minAmount!, depositCurrency, roundUp: true);
        if (min != null &&
            min.amount > BigInt.zero &&
            (smallestMin == null || min < smallestMin)) {
          smallestMin = min;
        }
      } else if (warning.code == "PROVIDER_REJECTED" &&
          warning.provider.toLowerCase() == "swapspace" &&
          details.maxAmount != null) {
        final max = _parseRouteAmount(details.maxAmount!, depositCurrency);
        if (max != null &&
            max.amount > BigInt.zero &&
            (largestMax == null || max > largestMax)) {
          largestMax = max;
        }
      }
    }
    if (smallestMin != null) {
      return (min: smallestMin, max: null);
    }
    if (largestMax != null) {
      return (min: null, max: largestMax);
    }
    return null;
  }

  Set<String> _candidateProviders({required bool isFixedRate}) => routeProviders
      .where((provider) =>
          _catalogRouteProviders.contains(provider) &&
          enabledRouteProviders.contains(provider) &&
          (!isFixedRate || _fixedRateRouteProviders.contains(provider)))
      .toSet();

  bool _isCandidateProvider(String provider, {required bool isFixedRate}) =>
      _candidateProviders(isFixedRate: isFixedRate).contains(provider.toLowerCase());

  String? _noRouteWarningMessage(
    List<PegarouteRouteWarning> warnings, {
    required bool isFixedRate,
  }) {
    for (final code in _noRoutePrecedence) {
      for (final warning in warnings) {
        if (warning.code != code ||
            !_isCandidateProvider(warning.provider, isFixedRate: isFixedRate)) {
          continue;
        }
        final message = warning.userMessage.trim().isEmpty
            ? warning.message
            : warning.userMessage;
        if (message.trim().isNotEmpty) {
          return message;
        }
      }
    }
    return null;
  }

  void _syncSettings() {
    final store = settingsStore;
    if (store == null) {
      return;
    }
    enabledRouteProviders = routeProviders
        .where((provider) => store.pegarouteProviderStates[provider] ?? true)
        .toSet();
  }

  PegarouteQuoteRoute _bestRoute(List<PegarouteQuoteRoute> routes, CryptoCurrency payout) {
    PegarouteQuoteRoute? best;
    Money? bestOutput;
    for (final route in routes) {
      final output = _parseRouteAmount(route.expectedOutput, payout);
      if (output == null) {
        continue;
      }
      if (bestOutput == null || output > bestOutput) {
        best = route;
        bestOutput = output;
      }
    }
    if (best == null) {
      throw _PegarouteException("Pegaroute returned no usable route");
    }
    return best;
  }

  PegarouteQuoteRoute _bestFixedRoute(
    List<PegarouteQuoteRoute> routes,
    CryptoCurrency deposit,
    CryptoCurrency payout,
  ) {
    PegarouteQuoteRoute? best;
    Money? bestInput;
    Money? bestOutput;
    for (final route in routes) {
      final input = Money.tryParse(route.inputAmount, deposit);
      final output = _parseRouteAmount(route.expectedOutput, payout);
      if (input == null || output == null || input.amount <= BigInt.zero) {
        continue;
      }
      final isBetter = best == null ||
          input < bestInput! ||
          (input == bestInput && output > (bestOutput ?? Money.zero(payout))) ||
          (input == bestInput &&
              output == bestOutput &&
              route.estimatedTimeSeconds < best.estimatedTimeSeconds);
      if (isBetter) {
        best = route;
        bestInput = input;
        bestOutput = output;
      }
    }
    if (best == null) {
      throw _PegarouteException("Pegaroute returned no usable route");
    }
    return best;
  }

  Future<PegarouteAsset> _resolveAsset(CryptoCurrency currency, List<PegarouteChain> chains) async {
    if (currency == CryptoCurrency.ltcmweb) {
      throw _PegarouteException("Pegaroute does not support Litecoin MWEB");
    }
    final chain = _mapper.chainIdFor(currency, chains);
    if (chain == null) {
      throw _PegarouteException("Unsupported Pegaroute currency: ${currency.title}");
    }
    final tokens = await _getTokens(chain);
    final asset = _mapper.assetFor(currency, chains: chains, tokens: tokens);
    if (asset == null) {
      throw _PegarouteException("Unsupported Pegaroute currency: ${currency.title}");
    }
    return asset;
  }

  Future<List<PegarouteChain>> _getChains() async {
    final fetchedAt = _chainsFetchedAt;
    final chains = _chains;
    if (chains != null && fetchedAt != null && DateTime.now().difference(fetchedAt) < _catalogTtl) {
      return chains;
    }
    final response = await _send(const PegarouteChainsRequest());
    _chains = response.chains;
    _chainsFetchedAt = DateTime.now();
    return response.chains;
  }

  Future<List<PegarouteToken>> _getTokens(String chain) async {
    final cached = _tokens[chain];
    if (cached != null && DateTime.now().difference(cached.fetchedAt) < _catalogTtl) {
      return cached.tokens;
    }
    final response = await _send(PegarouteTokensRequest(chain: chain));
    _tokens[chain] = (tokens: response.tokens, fetchedAt: DateTime.now());
    return response.tokens;
  }

  void _requireApiKey() {
    if (_apiKey.isEmpty) {
      throw _PegarouteException("Pegaroute API key is not configured");
    }
  }

  Future<T> _send<T>(ApiRequest<T> request) async {
    _requireApiKey();
    _throwIfRateLimited();
    try {
      return await _api.send(request);
    } on ProviderHttpException catch (e) {
      if (e.statusCode == 429 || _isRateLimitedCode(_errorCode(e))) {
        final seconds = _retryAfterSeconds(e);
        _rateLimitedUntil = DateTime.now().add(Duration(seconds: seconds < 0 ? 0 : seconds));
      }
      rethrow;
    }
  }

  void _throwIfRateLimited() {
    final until = _rateLimitedUntil;
    if (until == null) {
      return;
    }
    if (DateTime.now().isBefore(until)) {
      throw _PegarouteException("Pegaroute is rate limited");
    }
    _rateLimitedUntil = null;
  }

  static bool _isRetryableRegistrationError(Object error) =>
      error is! ProviderHttpException ||
      error.statusCode == 408 ||
      error.statusCode == 429 ||
      error.statusCode >= 500;

  static bool _isRateLimitedCode(String? code) =>
      code == "RATE_LIMITED" || code == "TRANSFER_LIMIT_EXCEEDED";

  static int _retryAfterSeconds(ProviderHttpException e) {
    final header = int.tryParse(e.headers["retry-after"] ?? "");
    if (header != null) {
      return header;
    }
    final json = e.json;
    if (json is Map<String, dynamic>) {
      final error = json["error"];
      if (error is Map<String, dynamic>) {
        final value = error["retryAfterSeconds"];
        if (value is num) {
          return value.toInt();
        }
      }
    }
    return 1;
  }

  static String? _errorCode(ProviderHttpException e) {
    final json = e.json;
    if (json is Map<String, dynamic>) {
      final error = json["error"];
      if (error is Map<String, dynamic>) {
        return error["code"]?.toString();
      }
    }
    return null;
  }

  static PegarouteQuoteResponse? _quoteFromPromotedError(ProviderHttpException httpError) {
    final json = httpError.json;
    if (json is! Map<String, dynamic>) {
      return null;
    }
    final PegarouteError error;
    try {
      error = PegarouteErrorResponse.fromJson(json).error;
    } catch (_) {
      return null;
    }
    final expectedStatus = switch (error.code) {
      "AMOUNT_TOO_LOW" => 400,
      "CHAIN_DISABLED" => 503,
      "DESTINATION_MEMO_UNSUPPORTED" => 400,
      _ => null,
    };
    final provider = error.provider?.trim();
    if (expectedStatus == null ||
        httpError.statusCode != expectedStatus ||
        provider == null ||
        provider.isEmpty) {
      return null;
    }
    final message = error.message.trim().isEmpty ? httpError.message : error.message;
    final userMessage = error.userMessage.trim().isEmpty ? message : error.userMessage;
    return PegarouteQuoteResponse(
      quoteId: "",
      expiresAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      routes: const [],
      warnings: [
        PegarouteRouteWarning(
          provider: provider,
          code: error.code,
          message: message,
          userMessage: userMessage,
          retryable: error.retryable,
          retryAfterSeconds: error.retryAfterSeconds,
          details: error.details,
        ),
      ],
    );
  }

  PegarouteTrade _tradeFromSwap(
    TradeRequest request,
    _SelectedQuote selection,
    PegarouteSwapResponse response,
  ) {
    final routeInput = Money.tryParse(selection.route.inputAmount, request.depositCurrency);
    if (routeInput == null || routeInput.amount <= BigInt.zero) {
      throw _PegarouteException("Pegaroute returned an invalid route input amount");
    }
    if (!request.isFixedRate && routeInput > request.depositAmount) {
      throw _PegarouteException("Pegaroute route input exceeds the requested amount");
    }

    final execution = response.execution;
    _validateExecution(
      request: request,
      selection: selection,
      execution: execution,
      routeInput: routeInput,
      hardwareWallet: isHardwareWallet?.call() ?? false,
    );

    final Money? payout = request.isFixedRate
        ? request.payoutAmount
        : _parseRouteAmount(response.route.expectedOutput, request.payoutCurrency) ??
            _parseRouteAmount(selection.route.expectedOutput, request.payoutCurrency);
    if (payout == null) {
      throw _PegarouteException("Pegaroute returned an invalid payout amount");
    }

    return PegarouteTrade(
      execution: execution,
      id: response.transactionId,
      provider: description,
      providerName: _providerDisplayName(selection.route.provider),
      state: TradeState.created,
      createdAt: DateTime.now(),
      fundingAddress: execution.to ?? "",
      payoutAddress: request.payoutAddress,
      refundAddress: request.refundAddress,
      depositAmount: routeInput,
      payoutAmount: payout,
      toAddressExtraId: request.toAddressExtraId,
      extraId: request.isExternalSend ? execution.memo : null,
      memo: execution.memo,
      routerData: "",
      routerValue: "",
      isExternalSend: request.isExternalSend,
    );
  }

  void _validateExecution({
    required TradeRequest request,
    required _SelectedQuote selection,
    required PegarouteSwapExecution execution,
    required Money routeInput,
    required bool hardwareWallet,
  }) {
    final chain = selection.fromAsset.chain.toUpperCase();
    final isEvm = selection.sourceEvmChainId != null;
    final isUtxo = const {"BTC", "LTC", "BCH", "DOGE", "ZEC", "DASH"}.contains(chain);
    final isSolana = chain == "SOL";
    final isTron = chain == "TRON";
    final isXmr = chain == "XMR";

    if (!isEvm && !isUtxo && !isSolana && !isTron && !isXmr) {
      throw _PegarouteException("Unsupported Pegaroute source chain: $chain");
    }

    if (execution.memo != null &&
        !isUtxo &&
        !isSolana &&
        !isTron &&
        !(request.isExternalSend && execution.mode == "deposit-transfer") &&
        !(isEvm && _isRouterDeposit(execution, selection, routeInput))) {
      throw _PegarouteException("Pegaroute execution has an unsupported memo");
    }

    if (request.isExternalSend &&
        (execution.mode == "serialized-tx" ||
            execution.mode == "contract-call" ||
            execution.approval != null ||
            execution.signature != null)) {
      throw _PegarouteException(
        "Pegaroute external sends only accept deposit transfer routes",
      );
    }

    if (chain == "BTC" &&
        execution.family == "utxo" &&
        execution.mode == "serialized-tx") {
      if (hardwareWallet) {
        throw _PegarouteException(
          "Pegaroute Bitcoin PSBT transactions are not supported on hardware wallets",
        );
      }
      if (execution.memo != null) {
        throw _PegarouteException("Pegaroute Bitcoin PSBT transactions do not support a memo");
      }
      final serialized = execution.serializedTransaction;
      if (serialized == null || serialized.isEmpty) {
        throw _PegarouteException("Pegaroute Bitcoin transaction is empty");
      }
      if (execution.amount != null) {
        _requireAmount(execution.amount, routeInput);
      }
      if (execution.to != null) {
        _validateRecipient(execution.to, chain);
      }
      return;
    }

    if (isSolana && execution.family == "solana" && execution.mode == "serialized-tx") {
      if (hardwareWallet) {
        throw _PegarouteException(
          "Pegaroute Solana serialized transactions are not supported on hardware wallets",
        );
      }
      if (execution.memo != null) {
        throw _PegarouteException("Pegaroute Solana serialized transactions do not support a memo");
      }
      final serialized = execution.serializedTransaction;
      if (serialized == null || serialized.isEmpty) {
        throw _PegarouteException("Pegaroute Solana transaction is empty");
      }
      if (execution.amount != null) {
        _requireAmount(execution.amount, routeInput);
      }
      if (execution.to != null) {
        _validateRecipient(execution.to, chain);
      }
      return;
    }

    if (isEvm) {
      if (execution.family != "evm") {
        throw _PegarouteException("Unexpected Pegaroute execution family: ${execution.family}");
      }
      if (execution.chainId != selection.sourceEvmChainId) {
        throw _PegarouteException("Pegaroute execution chainId does not match the source chain");
      }
      if (execution.mode == "contract-call") {
        if (hardwareWallet) {
          throw _PegarouteException(
            "Pegaroute contract calls are not supported on hardware wallets",
          );
        }
        if (execution.data == null || execution.data!.isEmpty || execution.data == "0x") {
          throw _PegarouteException("Pegaroute EVM contract call has no calldata");
        }
        if (execution.transferAmount != null) {
          throw _PegarouteException("Pegaroute EVM contract call has an unexpected transfer amount");
        }
        final signature = execution.signature;
        if (signature != null &&
            (signature.method != "personal_sign" || signature.message.isEmpty)) {
          throw _PegarouteException("Pegaroute EVM contract call has an invalid signature request");
        }
        if (selection.fromAsset.isNative) {
          if (execution.approval != null || execution.value == null) {
            throw _PegarouteException("Pegaroute native contract call has an invalid amount");
          }
          _requireAmount(execution.value, routeInput);
        } else {
          final approval = execution.approval;
          if (approval != null) {
            _validateApproval(approval, selection, routeInput);
          } else if (!_isDirectTokenTransfer(execution, selection, routeInput)) {
            throw _PegarouteException("Pegaroute token contract call has no approval");
          }
        }
      } else {
        if (execution.data != null ||
            execution.approval != null ||
            execution.signature != null) {
          throw _PegarouteException("Pegaroute EVM contract call fields are not valid here");
        }
        if (selection.fromAsset.isNative) {
          if (execution.mode != "native-transfer" ||
              execution.value == null ||
              execution.transferAmount != null) {
            throw _PegarouteException("Unexpected Pegaroute execution mode: ${execution.mode}");
          }
          _requireAmount(execution.value, routeInput);
        } else {
          if (execution.mode != "erc20-transfer" ||
              execution.transferAmount == null ||
              execution.value != null) {
            throw _PegarouteException("Unexpected Pegaroute execution mode: ${execution.mode}");
          }
          _requireAmount(execution.transferAmount, routeInput);
        }
      }
    } else if (isUtxo) {
      if (execution.family != "utxo" || execution.mode != "payment-with-memo") {
        throw _PegarouteException(
          "Unexpected Pegaroute execution: ${execution.family}/${execution.mode}",
        );
      }
      _requireAmount(execution.amount, routeInput);
      if (execution.memo != null) {
        if (request.isExternalSend) {
          throw _PegarouteException(
            "Pegaroute external sends do not support UTXO memos",
          );
        }
        _validateUtxoMemo(
          execution.memo,
          chain: chain,
          hardwareWallet: hardwareWallet,
          depositCurrency: request.depositCurrency,
          payoutCurrency: request.payoutCurrency,
        );
      }
    } else if (isSolana || isTron) {
      final family = isSolana ? "solana" : "tron";
      if (execution.family != family || execution.mode != "deposit-transfer") {
        throw _PegarouteException(
          "Unexpected Pegaroute execution: ${execution.family}/${execution.mode}",
        );
      }
      _requireAmount(execution.amount, routeInput);
      if ((isSolana || isTron) && execution.memo != null) {
        if (request.isExternalSend) {
          if (execution.memo!.isEmpty) {
            throw _PegarouteException("Pegaroute memo is empty");
          }
        } else {
          _validateAccountMemo(
            execution.memo,
            chain: isSolana ? "SOL" : "TRON",
            hardwareWallet: hardwareWallet,
            nativeSource: selection.fromAsset.isNative &&
                request.depositCurrency == (isSolana ? CryptoCurrency.sol : CryptoCurrency.trx),
          );
        }
      }
    } else if (isXmr) {
      if (execution.family != "other" ||
          execution.mode != "deposit-transfer" ||
          execution.chain != "XMR") {
        throw _PegarouteException(
          "Unexpected Pegaroute execution: ${execution.family}/${execution.mode}",
        );
      }
      _requireAmount(execution.amount, routeInput);
    }

    _validateRecipient(execution.to, chain);
  }

  static String? _utxoChain(CryptoCurrency currency) => switch (currency) {
    CryptoCurrency.btc => "BTC",
    CryptoCurrency.ltc => "LTC",
    CryptoCurrency.bch => "BCH",
    CryptoCurrency.doge => "DOGE",
    _ => null,
  };

  static void _validateUtxoMemo(
    String? memo, {
    required String chain,
    required bool hardwareWallet,
    required CryptoCurrency depositCurrency,
    required CryptoCurrency payoutCurrency,
  }) {
    if (memo == null) {
      return;
    }
    if (!_utxoMemoChains.contains(chain)) {
      throw _PegarouteException("Pegaroute execution has an unsupported memo");
    }
    if (memo.isEmpty) {
      throw _PegarouteException("Pegaroute memo is empty");
    }
    if (utf8.encode(memo).length > _maxMemoBytes) {
      throw _PegarouteException("Pegaroute memo exceeds $_maxMemoBytes UTF-8 bytes");
    }
    // The hardware PSBT path carries no OP_RETURN; memo routes stay disabled until tested per device.
    if (hardwareWallet) {
      throw _PegarouteException("Pegaroute memo deposits are not supported on hardware wallets");
    }
    if (chain == "LTC" &&
        (depositCurrency == CryptoCurrency.ltcmweb || payoutCurrency == CryptoCurrency.ltcmweb)) {
      throw _PegarouteException("Pegaroute does not support Litecoin MWEB");
    }
  }

  static void _validateAccountMemo(
    String? memo, {
    required String chain,
    required bool hardwareWallet,
    required bool nativeSource,
  }) {
    if (memo == null) {
      return;
    }
    final nativeSymbol = chain == "TRON" ? "TRX" : "SOL";
    if (chain != "TRON" && !nativeSource) {
      throw _PegarouteException("Pegaroute memo deposits require native $nativeSymbol");
    }
    if (memo.isEmpty) {
      throw _PegarouteException("Pegaroute memo is empty");
    }
    final maxBytes = _accountMemoMaxBytes[chain]!;
    if (utf8.encode(memo).length > maxBytes) {
      throw _PegarouteException("Pegaroute memo exceeds $maxBytes UTF-8 bytes");
    }
    if (hardwareWallet) {
      throw _PegarouteException("Pegaroute memo deposits are not supported on hardware wallets");
    }
  }

  static String _memoForBuilder(String memo) {
    if (!_hexBytesPattern.hasMatch(memo)) {
      return memo;
    }
    // bitcoin_base StringUtils.toBytes decodes even-length hex strings before writing
    // OP_RETURN data, so hex-encode hex-looking memos to keep the original UTF-8 bytes.
    return utf8.encode(memo).map((byte) => byte.toRadixString(16).padLeft(2, "0")).join();
  }

  void _requireAmount(PegarouteTokenAmount? amount, Money routeInput) {
    if (amount == null || amount.baseUnits != routeInput.amount) {
      throw _PegarouteException("Pegaroute execution amount does not match the quoted route input");
    }
  }

  static final _erc20TransferData = RegExp(
    r"^0xa9059cbb0{24}([0-9a-f]{40})([0-9a-f]{64})(?:[0-9a-f]{2}){0,32}$",
    caseSensitive: false,
  );

  /// A direct ERC-20 transfer of the exact route input needs no approval. Squid uses it for deposit
  /// addresses and appends an order reference of up to 32 bytes.
  static bool _isDirectTokenTransfer(
    PegarouteSwapExecution execution,
    _SelectedQuote selection,
    Money routeInput,
  ) {
    final tokenContract = _tokenContract(selection);
    final transfer = _erc20TransferData.firstMatch(execution.data ?? "");
    return transfer != null &&
        tokenContract != null &&
        execution.to?.toLowerCase() == tokenContract &&
        (execution.value?.baseUnits ?? BigInt.zero) == BigInt.zero &&
        !_isZeroAddress("0x${transfer.group(1)}") &&
        transfer.group(1)!.toLowerCase() != tokenContract.substring(2) &&
        BigInt.parse(transfer.group(2)!, radix: 16) == routeInput.amount;
  }

  /// THORChain and Maya EVM deposits call `depositWithExpiry(vault, asset, amount, memo, expiry)` on
  /// their router. The memo is already in the calldata, so it needs no separate handling as long as
  /// it is the same one, for the exact route input.
  static bool _isRouterDeposit(
    PegarouteSwapExecution execution,
    _SelectedQuote selection,
    Money routeInput,
  ) {
    final memo = execution.memo;
    if (execution.mode != "contract-call" || memo == null || memo.isEmpty) {
      return false;
    }
    final asset = selection.fromAsset.isNative ? "0x${"0" * 40}" : _tokenContract(selection);
    final approval = execution.approval;
    if (asset == null ||
        (approval != null && approval.spender.toLowerCase() != execution.to?.toLowerCase())) {
      return false;
    }

    String word(BigInt value) => value.toRadixString(16).padLeft(64, "0");
    final memoBytes = utf8.encode(memo);
    final memoHex = memoBytes.map((byte) => byte.toRadixString(16).padLeft(2, "0")).join();
    final paddedMemo = memoHex.padRight((memoHex.length + 63) ~/ 64 * 64, "0");
    final deposit = RegExp(
      "^0x44bc937b0{24}([0-9a-f]{40})"
      "${asset.substring(2).padLeft(64, "0")}"
      "${word(routeInput.amount)}"
      "${word(BigInt.from(160))}"
      "[0-9a-f]{64}"
      "${word(BigInt.from(memoBytes.length))}$paddedMemo\$",
      caseSensitive: false,
    ).firstMatch(execution.data ?? "");
    return deposit != null && !_isZeroAddress("0x${deposit.group(1)}");
  }

  static String? _tokenContract(_SelectedQuote selection) {
    final tokenId = selection.fromAsset.token;
    final separator = tokenId.lastIndexOf("-");
    return separator < 0 ? null : tokenId.substring(separator + 1).toLowerCase();
  }

  void _validateApproval(
    PegarouteEvmApproval approval,
    _SelectedQuote selection,
    Money routeInput,
  ) {
    if (!_isEvmAddress(approval.spender) || _isZeroAddress(approval.spender)) {
      throw _PegarouteException("Pegaroute approval has an invalid spender");
    }
    if (!_isEvmAddress(approval.tokenAddress) || _isZeroAddress(approval.tokenAddress)) {
      throw _PegarouteException("Pegaroute approval has an invalid token address");
    }
    final tokenContract = _tokenContract(selection);
    if (tokenContract == null || tokenContract != approval.tokenAddress.toLowerCase()) {
      throw _PegarouteException("Pegaroute approval token does not match the route input");
    }
    _requireAmount(approval.amount, routeInput);
  }

  static bool _isEvmAddress(String address) => RegExp(r"^0x[0-9a-fA-F]{40}$").hasMatch(address);

  static bool _isZeroAddress(String address) =>
      address.toLowerCase() == "0x${"0" * 40}";

  static bool _isValidAddress(String address, String chain) {
    if (chain == "LTC" && address.toLowerCase().startsWith("ltcmweb")) {
      return false;
    }
    return switch (chain) {
      "ETH" ||
      "BSC" ||
      "BASE" ||
      "ARBITRUM" ||
      "POLYGON" ||
      "ROBINHOOD" ||
      "AVAX" => RegExp(r"^0x[0-9a-fA-F]{40}$").hasMatch(address),
      "BTC" => RegExp(r"^(bc1[0-9a-z]{20,87}|[13][1-9A-HJ-NP-Za-km-z]{25,34})$").hasMatch(address),
      "LTC" => RegExp(
        r"^(ltc1[0-9a-z]{20,87}|[LM3][1-9A-HJ-NP-Za-km-z]{25,34})$",
      ).hasMatch(address),
      "BCH" =>
        RegExp(r"^(bitcoincash:)?[qp][0-9a-z]{41,42}$").hasMatch(address) ||
            RegExp(r"^[13][1-9A-HJ-NP-Za-km-z]{25,34}$").hasMatch(address),
      "DOGE" => RegExp(r"^D[1-9A-HJ-NP-Za-km-z]{25,34}$").hasMatch(address),
      "ZEC" => RegExp(r"^t[13][1-9A-HJ-NP-Za-km-z]{33}$").hasMatch(address),
      "DASH" => RegExp(r"^X[1-9A-HJ-NP-Za-km-z]{25,34}$").hasMatch(address),
      "SOL" => RegExp(r"^[1-9A-HJ-NP-Za-km-z]{32,44}$").hasMatch(address),
      "TRON" => RegExp(r"^T[1-9A-HJ-NP-Za-km-z]{33}$").hasMatch(address),
      "XMR" => RegExp(r"^(?:4|8)[0-9a-zA-Z]{94}$|^[0-9a-zA-Z]{106}$").hasMatch(address),
      _ => false,
    };
  }

  void _validateRecipient(String? to, String chain) {
    final address = to?.trim() ?? "";
    if (address.isEmpty) {
      throw _PegarouteException("Pegaroute execution has no recipient address");
    }
    if (chain == "LTC" && address.toLowerCase().startsWith("ltcmweb")) {
      throw _PegarouteException("Pegaroute does not support Litecoin MWEB");
    }
    if (!_isValidAddress(address, chain)) {
      throw _PegarouteException("Pegaroute execution recipient is not valid for $chain");
    }
  }

  static bool _isPlainDeposit(PegarouteSwapExecution execution) {
    if (execution.memo != null) {
      return false;
    }
    return switch (execution.family) {
      "evm" => execution.mode == "native-transfer" || execution.mode == "erc20-transfer",
      "utxo" => execution.mode == "payment-with-memo",
      "solana" || "tron" => execution.mode == "deposit-transfer",
      "other" => execution.mode == "deposit-transfer" && execution.chain == "XMR",
      _ => false,
    };
  }

  static TradeState _stateFor(PegarouteSwapStatusResponse status) {
    final refund = status.refund;
    if (refund != null && refund.status != "completed") {
      return TradeState.refund;
    }
    return _stateForInternalStatus(status.internalStatus);
  }

  static TradeState _stateForInternalStatus(String internalStatus) => switch (internalStatus) {
    "pending" => TradeState.created,
    "submitted" => TradeState.confirming,
    "executing" => TradeState.exchanging,
    "confirming" => TradeState.sending,
    "completed" => TradeState.completed,
    "failed" => TradeState.failed,
    "refunded" => TradeState.refunded,
    _ => TradeState.deserialize(raw: internalStatus),
  };

  static bool _isRefund(PegarouteSwapStatusResponse status, TradeState state) =>
      status.refund != null || state == TradeState.refund || state == TradeState.refunded;

  static String _providerDisplayName(String provider) => switch (provider.toLowerCase()) {
    "instaswap" => "Instaswap",
    "thorchain" => "THORChain",
    "maya" => "Maya",
    "squid" => "Squid",
    "openocean" => "OpenOcean",
    "swapspace" => "SwapSpace",
    _ => provider,
  };
}
