import "dart:async";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/provider_registry.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/rates/rate_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/provider_selector_page.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockSwapBloc extends Mock implements SwapBloc {}

class _TestProvider extends Fake implements ExchangeProvider {
  _TestProvider(this.description, this.modes);

  @override
  final ExchangeProviderDescription description;

  final Set<ConfidentialMode> modes;

  @override
  bool get supportsFixedRate => true;

  @override
  bool supportsConfidentialMode(ConfidentialMode mode) => modes.contains(mode);

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async => ProviderRate(
    provider: description,
    rate: ExchangeRate.fromAmounts(
      Money.parse("1", request.depositCurrency),
      Money.parse("2", request.payoutCurrency),
    ),
    limits: ExchangeLimits(),
  );
}

class _Registry extends Fake implements ExchangeProviderRegistry {
  _Registry(List<_TestProvider> providers)
    : _providers = {for (final provider in providers) provider.description: provider};

  final Map<ExchangeProviderDescription, _TestProvider> _providers;

  @override
  ExchangeProvider getProvider(ExchangeProviderDescription description) => _providers[description]!;
}

SwapInputState _state({
  required ConfidentialMode mode,
  required List<ExchangeProviderDescription> enabledProviders,
}) => SwapInputState(
  hasSwapAll: false,
  memo: "",
  depositAmount: SwapAmount(
    cryptoAmount: Money.parse("1", CryptoCurrency.btc),
    fiatAmount: Money.zero(FiatCurrency.usd),
  ),
  payoutAmount: SwapAmount(
    cryptoAmount: Money.zero(CryptoCurrency.xmr),
    fiatAmount: Money.zero(FiatCurrency.usd),
  ),
  source: const ExternalSwapSource(""),
  payoutAddress: null,
  isFixedRate: false,
  availableProviders: enabledProviders,
  enabledProviders: enabledProviders,
  forceDecentralizedProviders: false,
  coinSelection: const AllCoinSelection(),
  confidentialMode: mode,
);

Future<void> _pump(WidgetTester tester, SwapBloc bloc) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale("en"),
      home: Scaffold(body: ProviderSelectorPage(bloc: bloc)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    S.current = const S();
  });

  testWidgets("private mode shows only supporting providers and hides a stale best rate", (tester) async {
    final changeNow = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
    );
    final swapsXyz = _TestProvider(
      ExchangeProviderDescription.swapsXyz,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final registry = _Registry([changeNow, swapsXyz]);
    final rates = RateCubit(registry: registry);
    addTearDown(rates.close);
    await rates.fetchRates(
      [ExchangeProviderDescription.changeNow],
      FloatingRateRequest(
        depositAmount: Money.parse("1", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.xmr,
      ),
      isExternalSend: false,
    );
    expect(rates.state, isA<RatesLoaded>());

    final states = StreamController<SwapState>();
    addTearDown(states.close);
    final bloc = _MockSwapBloc();
    when(() => bloc.rateCubit).thenReturn(rates);
    when(() => bloc.state).thenReturn(
      _state(
        mode: ConfidentialMode.private,
        enabledProviders: const [
          ExchangeProviderDescription.changeNow,
          ExchangeProviderDescription.swapsXyz,
        ],
      ),
    );
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await _pump(tester, bloc);

    expect(find.text(ExchangeProviderDescription.changeNow.title), findsNothing);
    expect(find.text(S.current.best_rate), findsNothing);
    expect(find.text(ExchangeProviderDescription.swapsXyz.title), findsOneWidget);
  });

  testWidgets("ZK hides the centralized section when no centralized provider supports it", (tester) async {
    final changeNow = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
    );
    final nearIntents = _TestProvider(
      ExchangeProviderDescription.nearIntents,
      const {ConfidentialMode.standard, ConfidentialMode.zk},
    );
    final rates = RateCubit(registry: _Registry([changeNow, nearIntents]));
    addTearDown(rates.close);
    final states = StreamController<SwapState>();
    addTearDown(states.close);
    final bloc = _MockSwapBloc();
    when(() => bloc.rateCubit).thenReturn(rates);
    when(() => bloc.state).thenReturn(
      _state(
        mode: ConfidentialMode.zk,
        enabledProviders: const [
          ExchangeProviderDescription.changeNow,
          ExchangeProviderDescription.nearIntents,
        ],
      ),
    );
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await _pump(tester, bloc);

    expect(find.text(S.current.decentralized), findsOneWidget);
    expect(find.text(S.current.centralized), findsNothing);
    expect(find.text(ExchangeProviderDescription.nearIntents.title), findsOneWidget);
    expect(find.text(ExchangeProviderDescription.changeNow.title), findsNothing);
  });

  testWidgets("standard mode keeps the best rate row and all enabled providers", (tester) async {
    final changeNow = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard},
    );
    final swapsXyz = _TestProvider(
      ExchangeProviderDescription.swapsXyz,
      const {ConfidentialMode.standard},
    );
    final registry = _Registry([changeNow, swapsXyz]);
    final rates = RateCubit(registry: registry);
    addTearDown(rates.close);
    await rates.fetchRates(
      [ExchangeProviderDescription.changeNow],
      FloatingRateRequest(
        depositAmount: Money.parse("1", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.xmr,
      ),
      isExternalSend: false,
    );

    final states = StreamController<SwapState>();
    addTearDown(states.close);
    final bloc = _MockSwapBloc();
    when(() => bloc.rateCubit).thenReturn(rates);
    when(() => bloc.state).thenReturn(
      _state(
        mode: ConfidentialMode.standard,
        enabledProviders: const [
          ExchangeProviderDescription.changeNow,
          ExchangeProviderDescription.swapsXyz,
        ],
      ),
    );
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await _pump(tester, bloc);

    expect(find.text(S.current.best_rate), findsOneWidget);
    expect(find.text(ExchangeProviderDescription.changeNow.title), findsWidgets);
    expect(find.text(ExchangeProviderDescription.swapsXyz.title), findsOneWidget);
  });
}
