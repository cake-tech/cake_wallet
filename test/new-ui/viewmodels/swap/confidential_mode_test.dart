import "dart:async";

import "package:cake_wallet/core/address_resolver/address_resolver_service.dart";
import "package:cake_wallet/core/trade_monitor.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/services/transaction_service.dart";
import "package:cake_wallet/new-ui/services/wallet_switch_service.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/currency_provider.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/provider_registry.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/rates/rate_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/swap_address_resolver.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/trade_creator.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/fees_helper.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_address.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockFeesHelper extends Mock implements FeesHelper {}

class _MockTradeCreator extends Mock implements TradeCreator {}

class _MockAddressResolver extends Mock implements SwapAddressResolver {}

class _MockAddressResolverService extends Mock implements AddressResolverService {}

class _MockTransactionService extends Mock implements TransactionService {}

class _MockTradeMonitor extends Mock implements TradeMonitor {}

class _MockWalletSwitchService extends Mock implements WalletSwitchService {}

class _MockCurrencyStore extends Mock implements SwapCurrencyStore {}

class _MockAmountFactory extends Mock implements SwapAmountFactory {}

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock implements WalletBase {}

class _MockWalletInfo extends Mock implements WalletInfo {}

class _FakeTrade extends Fake implements Trade {}

class _TestProvider extends Fake implements ExchangeProvider {
  _TestProvider(
    this.description,
    this.modes, {
    this.onFetchRate,
  });

  @override
  final ExchangeProviderDescription description;

  final Set<ConfidentialMode> modes;
  final Future<ProviderRate> Function(RateRequest request)? onFetchRate;
  int fetchCalls = 0;

  @override
  bool get supportsFixedRate => true;

  @override
  bool supportsConfidentialMode(ConfidentialMode mode) => modes.contains(mode);

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    fetchCalls++;
    if (onFetchRate != null) {
      return onFetchRate!(request);
    }
    return _rateFor(description, request, "2");
  }
}

class _MapRegistry extends Fake implements ExchangeProviderRegistry {
  _MapRegistry(List<_TestProvider> providers)
    : _providers = {for (final provider in providers) provider.description: provider},
      allProviders = [for (final provider in providers) provider.description];

  final Map<ExchangeProviderDescription, _TestProvider> _providers;
  @override
  final List<ExchangeProviderDescription> allProviders;
  @override
  List<ExchangeProviderDescription> get enabledProviders => allProviders;

  int updateCalls = 0;

  @override
  ExchangeProvider getProvider(ExchangeProviderDescription description) => _providers[description]!;

  @override
  Future<void> updateProviders(List<ExchangeProviderDescription> newProviders) async {
    updateCalls++;
  }
}

ProviderRate _rateFor(
  ExchangeProviderDescription provider,
  RateRequest request,
  String quote,
) => ProviderRate(
  provider: provider,
  rate: ExchangeRate.fromAmounts(
    Money.parse("1", request.depositCurrency),
    Money.parse(quote, request.payoutCurrency),
  ),
  limits: ExchangeLimits(),
);

class _RecordingRateCubit extends RateCubit {
  _RecordingRateCubit({required super.registry});

  final queried = <RateRequest>[];

  @override
  Future<void> fetchRates(
    List<ExchangeProviderDescription> providers,
    RateRequest request, {
    required bool isExternalSend,
    bool isSwapAll = false,
  }) async {
    queried.add(request);
    await super.fetchRates(
      providers,
      request,
      isExternalSend: isExternalSend,
      isSwapAll: isSwapAll,
    );
  }
}

class _MismatchedRateCubit extends RateCubit {
  _MismatchedRateCubit({required super.registry});

  int calls = 0;

  @override
  Future<void> fetchRates(
    List<ExchangeProviderDescription> providers,
    RateRequest request, {
    required bool isExternalSend,
    bool isSwapAll = false,
  }) async {
    calls++;
    if (calls == 1) {
      emit(RatesNotFound(request));
      return;
    }
    final stale = FloatingRateRequest(
      depositAmount: Money.parse("1", CryptoCurrency.btc),
      payoutCurrency: CryptoCurrency.xmr,
      confidentialMode: ConfidentialMode.private,
    );
    emit(
      RatesLoaded(stale, [
        ProviderRate(
          provider: ExchangeProviderDescription.changeNow,
          rate: ExchangeRate.fromAmounts(
            Money.parse("1", CryptoCurrency.btc),
            Money.parse("10", CryptoCurrency.xmr),
          ),
          limits: ExchangeLimits(),
        ),
      ]),
    );
  }
}

class _SharedSettings {
  _SharedSettings(ConfidentialMode initialMode) : modes = [initialMode] {
    mock = _MockSettingsStore();
    when(() => mock.fiatCurrency).thenReturn(FiatCurrency.usd);
    when(() => mock.forceDecentralizedExchanges).thenReturn(false);
    when(() => mock.confidentialMode).thenAnswer((_) => modes.single);
    when(() => mock.setConfidentialMode(any())).thenAnswer((invocation) async {
      modes[0] = invocation.positionalArguments.single as ConfidentialMode;
    });
  }

  final List<ConfidentialMode> modes;
  late final _MockSettingsStore mock;
}

class _TestHarness {
  _TestHarness({
    required this.bloc,
    required this.rates,
    required this.settingsMode,
    required this.registry,
    required this.creator,
    required this.addressResolver,
    required this.walletInfo,
  });

  final SwapBloc bloc;
  final RateCubit rates;
  final List<ConfidentialMode> settingsMode;
  final _MapRegistry registry;
  final _MockTradeCreator creator;
  final _MockAddressResolver addressResolver;
  final _MockWalletInfo walletInfo;

  ConfidentialMode get currentSettingsMode => settingsMode.single;
}

Future<_TestHarness> _buildHarness({
  required List<_TestProvider> providers,
  ConfidentialMode initialMode = ConfidentialMode.standard,
  RateCubit Function(ExchangeProviderRegistry)? rateCubitFactory,
  _SharedSettings? sharedSettings,
}) async {
  final registry = _MapRegistry(providers);
  final shared = sharedSettings ?? _SharedSettings(initialMode);
  final settingsMode = shared.modes;
  final settings = shared.mock;
  final wallet = _MockWallet();
  final walletInfo = _MockWalletInfo();
  when(() => walletInfo.internalId).thenReturn(1);
  when(() => wallet.currency).thenReturn(CryptoCurrency.btc);
  when(() => wallet.type).thenReturn(WalletType.ethereum);
  when(() => wallet.isHardwareWallet).thenReturn(false);
  when(() => wallet.walletInfo).thenReturn(walletInfo);
  final appStore = _MockAppStore();
  when(() => appStore.wallet).thenReturn(wallet);
  when(() => appStore.settingsStore).thenReturn(settings);
  final amounts = _MockAmountFactory();
  when(() => amounts.hasSwapAll).thenReturn(false);
  when(() => amounts.getSwapAmount(any(), any())).thenAnswer(
    (invocation) async => SwapAmount(
      cryptoAmount: invocation.positionalArguments[0] as Money,
      fiatAmount: Money.zero(FiatCurrency.usd),
    ),
  );
  final fees = _MockFeesHelper();
  when(() => fees.isLowFee).thenReturn(false);
  final creator = _MockTradeCreator();
  when(() => creator.createTrade(any(), any())).thenAnswer((_) async => null);
  final addressResolver = _MockAddressResolver();
  when(() => addressResolver.resolveRefundAddress(any(), any())).thenAnswer((_) async => "refund");
  when(() => addressResolver.resolvePayoutAddress(any(), any())).thenAnswer((_) async => "payout");
  when(() => addressResolver.lightningInvoiceFor(any())).thenAnswer((_) async => null);
  final rates = (rateCubitFactory ?? (registry) => RateCubit(registry: registry))(registry);
  final bloc = SwapBloc(
    feesHelper: fees,
    creator: creator,
    addressResolver: addressResolver,
    addressResolverService: _MockAddressResolverService(),
    transactionService: _MockTransactionService(),
    tradeMonitor: _MockTradeMonitor(),
    walletSwitchService: _MockWalletSwitchService(),
    rateCubit: rates,
    currencyStore: _MockCurrencyStore(),
    amountFactory: amounts,
    registry: registry,
    appStore: appStore,
  );
  await pumpEventQueue();
  return _TestHarness(
    bloc: bloc,
    rates: rates,
    settingsMode: settingsMode,
    registry: registry,
    creator: creator,
    addressResolver: addressResolver,
    walletInfo: walletInfo,
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeTrade());
    S.current = const S();
    registerFallbackValue(ConfidentialMode.standard);
    registerFallbackValue(ConfidentialModeChanged(ConfidentialMode.standard));
    registerFallbackValue(Money.zero(CryptoCurrency.btc));
    registerFallbackValue(CryptoCurrency.btc);
    registerFallbackValue(ExchangeProviderDescription.changeNow);
    registerFallbackValue(const ExternalSwapSource(""));
    registerFallbackValue(const ExternalSwapAddress("payout"));
    registerFallbackValue(<ProviderRate>[]);
    registerFallbackValue(
      TradeRequest(
        refundAddress: "refund",
        payoutAddress: "payout",
        depositAmount: Money.parse("1", CryptoCurrency.btc),
        payoutAmount: Money.parse("1", CryptoCurrency.xmr),
        isFixedRate: false,
      ),
    );
  });

  test("init reads the confidential mode from settings", () async {
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
    );
    final harness = await _buildHarness(
      providers: [provider],
      initialMode: ConfidentialMode.private,
    );
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });

    expect((harness.bloc.state as SwapInputState).confidentialMode, ConfidentialMode.private);
  });

  test("mode change writes setting, updates state, unpicks, reloads and keeps toggles", () async {
    final unsupported = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
    );
    final supported = _TestProvider(
      ExchangeProviderDescription.swapsXyz,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final harness = await _buildHarness(
      providers: [unsupported, supported],
      rateCubitFactory: (registry) => _RecordingRateCubit(registry: registry),
    );
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });

    harness.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();
    harness.bloc.add(const ForcedProviderSelected(ExchangeProviderDescription.changeNow));
    await pumpEventQueue();
    expect((harness.bloc.state as SwapInputState).forcedProvider, ExchangeProviderDescription.changeNow);
    unsupported.fetchCalls = 0;
    supported.fetchCalls = 0;

    harness.bloc.add(const ConfidentialModeChanged(ConfidentialMode.private));
    await pumpEventQueue();

    final state = harness.bloc.state as SwapInputState;
    expect(harness.currentSettingsMode, ConfidentialMode.private);
    expect(state.confidentialMode, ConfidentialMode.private);
    expect(state.forcedProvider, isNull);
    expect(state.enabledProviders, [
      ExchangeProviderDescription.changeNow,
      ExchangeProviderDescription.swapsXyz,
    ]);
    expect(harness.registry.updateCalls, 0);
    expect(unsupported.fetchCalls, 0);
    expect(supported.fetchCalls, 1);
    expect(harness.rates.state, isA<RatesLoaded>());
    expect((harness.rates.state as RatesLoaded).request.confidentialMode, ConfidentialMode.private);

    harness.bloc.add(const ConfidentialModeChanged(ConfidentialMode.standard));
    await pumpEventQueue();
    final standardState = harness.bloc.state as SwapInputState;
    expect(harness.currentSettingsMode, ConfidentialMode.standard);
    expect(standardState.confidentialMode, ConfidentialMode.standard);
    expect(standardState.enabledProviders, [
      ExchangeProviderDescription.changeNow,
      ExchangeProviderDescription.swapsXyz,
    ]);
    expect(harness.registry.updateCalls, 0);
  });

  test("late rates from the old mode are dropped and never update the screen amounts", () async {
    final oldCompleter = Completer<ProviderRate>();
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {
        ConfidentialMode.standard,
        ConfidentialMode.private,
      },
      onFetchRate: (request) => request.confidentialMode == ConfidentialMode.standard
          ? oldCompleter.future
          : Future.value(
              _rateFor(ExchangeProviderDescription.changeNow, request, "2"),
            ),
    );
    final harness = await _buildHarness(
      providers: [provider],
      rateCubitFactory: (registry) => _RecordingRateCubit(registry: registry),
    );
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });
    final seenRateStates = <RateState>[];
    final rateSubscription = harness.rates.stream.listen(seenRateStates.add);
    addTearDown(rateSubscription.cancel);

    harness.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();
    expect(provider.fetchCalls, 1);

    harness.bloc.add(const ConfidentialModeChanged(ConfidentialMode.private));
    await pumpEventQueue();
    expect(harness.rates.state, isA<RatesNotLoaded>());
    expect(harness.rates.state.request, isNull);

    oldCompleter.complete(
      _rateFor(
        ExchangeProviderDescription.changeNow,
        FloatingRateRequest(
          depositAmount: Money.parse("1", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.xmr,
        ),
        "10",
      ),
    );
    await pumpEventQueue();
    await pumpEventQueue();

    final state = harness.bloc.state as SwapInputState;
    expect(state.confidentialMode, ConfidentialMode.private);
    expect(harness.rates.state, isA<RatesLoaded>());
    expect((harness.rates.state as RatesLoaded).request.confidentialMode, ConfidentialMode.private);
    expect(state.payoutAmount.cryptoAmount, Money.parse("2", CryptoCurrency.xmr));
    expect(
      seenRateStates.where(
        (rateState) =>
            rateState is RatesLoaded &&
            rateState.request.confidentialMode == ConfidentialMode.standard,
      ),
      isEmpty,
    );
  });

  test("createSwap refuses rates that belong to another mode", () async {
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final harness = await _buildHarness(
      providers: [provider],
      rateCubitFactory: (registry) => _MismatchedRateCubit(registry: registry),
    );
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });

    harness.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();
    harness.bloc.add(
      PayoutAddressChanged(InternalWalletSwapAddress(_MockWalletInfo())),
    );
    await pumpEventQueue();
    harness.bloc.add(SwapInitiated());
    await pumpEventQueue();

    expect(harness.bloc.state, isA<SwapInitiationError>());
    verifyNever(() => harness.creator.createTrade(any(), any()));
  });

  test("mode change during swap creation stops before createTrade", () async {
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    late _TestHarness harness;
    harness = await _buildHarness(
      providers: [provider],
      rateCubitFactory: (registry) => _RecordingRateCubit(registry: registry),
    );
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });
    when(() => harness.addressResolver.resolveRefundAddress(any(), any())).thenAnswer(
      (invocation) async {
        harness.bloc.add(const ConfidentialModeChanged(ConfidentialMode.private));
        await pumpEventQueue();
        return "refund";
      },
    );

    harness.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();
    harness.bloc.add(PayoutAddressChanged(InternalWalletSwapAddress(_MockWalletInfo())));
    await pumpEventQueue();
    harness.bloc.add(SwapInitiated());
    await pumpEventQueue();
    await pumpEventQueue();

    expect(harness.bloc.state, isA<SwapInitiationError>());
    expect((harness.bloc.state as SwapStateWithInputs).confidentialMode, ConfidentialMode.private);
    expect(harness.currentSettingsMode, ConfidentialMode.private);
    verifyNever(() => harness.creator.createTrade(any(), any()));
  });

  test("mode change in an error state keeps the setting authoritative and loads no rates", () async {
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
    );
    final harness = await _buildHarness(
      providers: [provider],
      rateCubitFactory: (registry) => _RecordingRateCubit(registry: registry),
    );
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });

    harness.bloc.add(SwapInitiated());
    await pumpEventQueue();
    expect(harness.bloc.state, isA<SwapInitiationError>());
    final before = harness.bloc.state as SwapInitiationError;
    expect(before.confidentialMode, ConfidentialMode.standard);
    provider.fetchCalls = 0;

    harness.bloc.add(const ConfidentialModeChanged(ConfidentialMode.private));
    await pumpEventQueue();
    final after = harness.bloc.state as SwapInitiationError;
    expect(after.confidentialMode, ConfidentialMode.standard);
    expect(harness.currentSettingsMode, ConfidentialMode.private);
    expect(harness.rates.state, isA<RatesNotLoaded>());
    expect(harness.rates.state.request, isNull);

    harness.bloc.add(RatesLoadStarted());
    await pumpEventQueue();
    expect(provider.fetchCalls, 0);
    expect(harness.bloc.state, isA<SwapInitiationError>());
  });

  test("a second bloc syncs to a mode changed through another bloc", () async {
    final unsupported = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
    );
    final supported = _TestProvider(
      ExchangeProviderDescription.swapsXyz,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final shared = _SharedSettings(ConfidentialMode.standard);
    final first = await _buildHarness(
      providers: [unsupported, supported],
      sharedSettings: shared,
      rateCubitFactory: (registry) => _RecordingRateCubit(registry: registry),
    );
    final second = await _buildHarness(
      providers: [unsupported, supported],
      sharedSettings: shared,
      rateCubitFactory: (registry) => _RecordingRateCubit(registry: registry),
    );
    addTearDown(() async {
      await first.bloc.close();
      await first.rates.close();
      await second.bloc.close();
      await second.rates.close();
    });

    first.bloc.add(const ConfidentialModeChanged(ConfidentialMode.private));
    await pumpEventQueue();
    expect(shared.modes.single, ConfidentialMode.private);
    expect((second.bloc.state as SwapInputState).confidentialMode, ConfidentialMode.standard);

    unsupported.fetchCalls = 0;
    supported.fetchCalls = 0;
    second.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();

    final synced = second.bloc.state as SwapInputState;
    expect(synced.confidentialMode, ConfidentialMode.private);
    expect(unsupported.fetchCalls, 0);
    expect(supported.fetchCalls, 1);

    final requests = <TradeRequest>[];
    when(() => second.creator.createTrade(any(), any())).thenAnswer((invocation) {
      requests.add(invocation.positionalArguments[1] as TradeRequest);
      return Future<Trade?>.value(null);
    });
    second.bloc.add(PayoutAddressChanged(InternalWalletSwapAddress(_MockWalletInfo())));
    await pumpEventQueue();
    second.bloc.add(SwapInitiated());
    await pumpEventQueue();
    await pumpEventQueue();

    expect(requests, isNotEmpty);
    expect(requests.every((request) => request.confidentialMode == ConfidentialMode.private), isTrue);
    expect(unsupported.fetchCalls, 0);
  });

  test("creating state reports the request mode", () async {
    final state = SwapStateCreating(
      selectedProvider: ExchangeProviderDescription.changeNow,
      source: InternalSwapSource(_MockWalletInfo()),
      request: TradeRequest(
        refundAddress: "refund",
        payoutAddress: "payout",
        depositAmount: Money.parse("1", CryptoCurrency.btc),
        payoutAmount: Money.parse("2", CryptoCurrency.xmr),
        isFixedRate: false,
        confidentialMode: ConfidentialMode.zk,
      ),
      depositAmount: SwapAmount(
        cryptoAmount: Money.parse("1", CryptoCurrency.btc),
        fiatAmount: Money.zero(FiatCurrency.usd),
        isSwapAll: false,
      ),
      payoutAmount: SwapAmount(
        cryptoAmount: Money.parse("2", CryptoCurrency.xmr),
        fiatAmount: Money.zero(FiatCurrency.usd),
      ),
      payoutAddress: const ExternalSwapAddress("payout"),
    );

    expect(state.confidentialMode, ConfidentialMode.zk);
    expect(state.rateRequest.confidentialMode, ConfidentialMode.zk);
  });

  test("Swap tapped during a running load calls createTrade once", () async {
    final completers = <Completer<void>>[];
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
      onFetchRate: (request) async {
        final completer = Completer<void>();
        completers.add(completer);
        await completer.future;
        return _rateFor(ExchangeProviderDescription.changeNow, request, "2");
      },
    );
    final harness = await _buildHarness(providers: [provider]);
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });

    harness.bloc.add(PayoutAddressChanged(InternalWalletSwapAddress(_MockWalletInfo())));
    await pumpEventQueue();
    harness.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();
    harness.bloc.add(SwapInitiated());
    await pumpEventQueue();
    var index = 0;
    while (index < completers.length && index < 10) {
      completers[index++].complete();
      await pumpEventQueue();
    }

    verify(() => harness.creator.createTrade(any(), any())).called(1);
  });

  test("SourceChanged with initiateSwap during a running load calls createTrade once", () async {
    final completers = <Completer<void>>[];
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
      onFetchRate: (request) async {
        final completer = Completer<void>();
        completers.add(completer);
        await completer.future;
        return _rateFor(ExchangeProviderDescription.changeNow, request, "2");
      },
    );
    final harness = await _buildHarness(providers: [provider]);
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });

    harness.bloc.add(PayoutAddressChanged(InternalWalletSwapAddress(_MockWalletInfo())));
    await pumpEventQueue();
    harness.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();
    harness.bloc.add(
      SourceChanged(InternalSwapSource(harness.walletInfo), initiateSwap: true),
    );
    await pumpEventQueue();
    var index = 0;
    while (index < completers.length && index < 10) {
      completers[index++].complete();
      await pumpEventQueue();
    }

    verify(() => harness.creator.createTrade(any(), any())).called(1);
  });

  test("mode change while createTrade runs emits no trade state and does not persist", () async {
    final provider = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final harness = await _buildHarness(providers: [provider]);
    addTearDown(() async {
      await harness.bloc.close();
      await harness.rates.close();
    });
    final seen = <SwapState>[];
    final subscription = harness.bloc.stream.listen(seen.add);
    addTearDown(subscription.cancel);
    when(() => harness.creator.persistTrade(any())).thenAnswer((_) async {});
    when(() => harness.creator.createTrade(any(), any())).thenAnswer((invocation) async {
      final request = invocation.positionalArguments[1] as TradeRequest;
      harness.bloc.add(const ConfidentialModeChanged(ConfidentialMode.private));
      await pumpEventQueue();
      return Trade(
        id: "t",
        provider: ExchangeProviderDescription.changeNow,
        state: TradeState.created,
        createdAt: DateTime(2026),
        fundingAddress: "x",
        refundAddress: "r",
        payoutAddress: "p",
        depositAmount: request.depositAmount,
        payoutAmount: request.payoutAmount,
      );
    });

    harness.bloc.add(PayoutAddressChanged(InternalWalletSwapAddress(_MockWalletInfo())));
    harness.bloc.add(DepositAmountChanged(Money.parse("1", CryptoCurrency.btc)));
    await pumpEventQueue();
    harness.bloc.add(SwapInitiated());
    await pumpEventQueue();
    await pumpEventQueue();

    expect(seen.whereType<SwapStateWithTrade>(), isEmpty);
    verifyNever(() => harness.creator.persistTrade(any()));
  });
}
