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
import "package:cake_wallet/new-ui/widgets/swap_page/provider_options_page.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_checkbox_widget.dart";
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
  required List<ExchangeProviderDescription> availableProviders,
  required List<ExchangeProviderDescription> enabledProviders,
}) => SwapInputState(
  hasSwapAll: false,
  memo: "",
  depositAmount: SwapAmount(
    cryptoAmount: Money.zero(CryptoCurrency.btc),
    fiatAmount: Money.zero(FiatCurrency.usd),
  ),
  payoutAmount: SwapAmount(
    cryptoAmount: Money.zero(CryptoCurrency.xmr),
    fiatAmount: Money.zero(FiatCurrency.usd),
  ),
  source: const ExternalSwapSource(""),
  payoutAddress: null,
  isFixedRate: false,
  availableProviders: availableProviders,
  enabledProviders: enabledProviders,
  forceDecentralizedProviders: false,
  coinSelection: const AllCoinSelection(),
  confidentialMode: mode,
);

Future<void> _pump(WidgetTester tester, SwapBloc bloc) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale("en"),
      home: Scaffold(body: ProviderOptionsPage(bloc: bloc)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    S.current = const S();
    registerFallbackValue(
      const ProviderToggled(ExchangeProviderDescription.changeNow),
    );
  });

  testWidgets("private mode shows only supporting providers and their toggle works", (tester) async {
    final changeNow = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final nearIntents = _TestProvider(
      ExchangeProviderDescription.nearIntents,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final jupiter = _TestProvider(
      ExchangeProviderDescription.jupiter,
      const {ConfidentialMode.standard},
    );
    final rates = RateCubit(registry: _Registry([changeNow, nearIntents, jupiter]));
    addTearDown(rates.close);
    final states = StreamController<SwapState>();
    addTearDown(states.close);
    final bloc = _MockSwapBloc();
    when(() => bloc.rateCubit).thenReturn(rates);
    when(() => bloc.state).thenReturn(
      _state(
        mode: ConfidentialMode.private,
        availableProviders: const [
          ExchangeProviderDescription.changeNow,
          ExchangeProviderDescription.nearIntents,
          ExchangeProviderDescription.jupiter,
        ],
        enabledProviders: const [
          ExchangeProviderDescription.changeNow,
          ExchangeProviderDescription.nearIntents,
          ExchangeProviderDescription.jupiter,
        ],
      ),
    );
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await _pump(tester, bloc);

    expect(find.text(ExchangeProviderDescription.changeNow.title), findsOneWidget);
    expect(find.text(ExchangeProviderDescription.nearIntents.title), findsOneWidget);
    expect(find.text(ExchangeProviderDescription.jupiter.title), findsNothing);

    await tester.tap(find.text(ExchangeProviderDescription.changeNow.title));
    await tester.pump();
    verify(
      () => bloc.add(
        any(
          that: isA<ProviderToggled>().having(
            (event) => event.provider,
            "provider",
            ExchangeProviderDescription.changeNow,
          ),
        ),
      ),
    ).called(1);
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
        availableProviders: const [
          ExchangeProviderDescription.changeNow,
          ExchangeProviderDescription.nearIntents,
        ],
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

  testWidgets("toggles hidden in a private mode keep their values back in Standard", (tester) async {
    final changeNow = _TestProvider(
      ExchangeProviderDescription.changeNow,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final nearIntents = _TestProvider(
      ExchangeProviderDescription.nearIntents,
      const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    final jupiter = _TestProvider(
      ExchangeProviderDescription.jupiter,
      const {ConfidentialMode.standard},
    );
    final rates = RateCubit(registry: _Registry([changeNow, nearIntents, jupiter]));
    addTearDown(rates.close);
    final states = StreamController<SwapState>.broadcast();
    addTearDown(states.close);
    var current = _state(
      mode: ConfidentialMode.private,
      availableProviders: const [
        ExchangeProviderDescription.changeNow,
        ExchangeProviderDescription.nearIntents,
        ExchangeProviderDescription.jupiter,
      ],
      enabledProviders: const [
        ExchangeProviderDescription.nearIntents,
      ],
    );
    final bloc = _MockSwapBloc();
    when(() => bloc.rateCubit).thenReturn(rates);
    when(() => bloc.state).thenAnswer((_) => current);
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await _pump(tester, bloc);
    expect(find.text(ExchangeProviderDescription.jupiter.title), findsNothing);

    current = _state(
      mode: ConfidentialMode.standard,
      availableProviders: const [
        ExchangeProviderDescription.changeNow,
        ExchangeProviderDescription.nearIntents,
        ExchangeProviderDescription.jupiter,
      ],
      enabledProviders: const [
        ExchangeProviderDescription.nearIntents,
      ],
    );
    states.add(current);
    await tester.pumpAndSettle();

    final jupiterCheckbox = tester.widget<ListItemCheckboxWidget>(
      find.byWidgetPredicate(
        (widget) => widget is ListItemCheckboxWidget && widget.label == ExchangeProviderDescription.jupiter.title,
      ),
    );
    expect(jupiterCheckbox.value, isFalse);
    final changeNowCheckbox = tester.widget<ListItemCheckboxWidget>(
      find.byWidgetPredicate(
        (widget) => widget is ListItemCheckboxWidget && widget.label == ExchangeProviderDescription.changeNow.title,
      ),
    );
    expect(changeNowCheckbox.value, isFalse);
  });
}
