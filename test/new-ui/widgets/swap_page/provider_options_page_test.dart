import "dart:async";

import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_route_settings.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/rates/rate_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/pegaroute_providers_settings.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/provider_options_page.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/trocador_providers_settings.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_checkbox_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_selector_widget.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/view_model/settings/pegaroute_providers_view_model.dart";
import "package:cake_wallet/view_model/settings/trocador_providers_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" hide when;
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockSwapBloc extends Mock implements SwapBloc {}

class _FakePegarouteSettings extends Fake implements SettingsStore {
  @override
  final ObservableMap<String, bool> pegarouteProviderStates = ObservableMap.of({
    for (final provider in pegarouteAllRouteProviders) provider: true,
  });
}

class _FakeRateCubit extends Fake implements RateCubit {
  @override
  bool supportsConfidentialMode(ExchangeProviderDescription provider, ConfidentialMode mode) =>
      mode == ConfidentialMode.standard;
}

class _FakeTrocadorProvidersViewModel extends Fake implements TrocadorProvidersViewModel {
  @override
  bool get isLoading => false;

  @override
  Map<String, bool> get providerStates => const {};

  @override
  Map<String, String> get providerRatings => const {};
}

SwapInputState _inputState() => SwapInputState(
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
  availableProviders: const [
    ExchangeProviderDescription.trocador,
    ExchangeProviderDescription.changeNow,
    ExchangeProviderDescription.jupiter,
    ExchangeProviderDescription.pegaroute,
    ExchangeProviderDescription.pegarouteCex,
  ],
  enabledProviders: const [
    ExchangeProviderDescription.trocador,
    ExchangeProviderDescription.changeNow,
    ExchangeProviderDescription.jupiter,
    ExchangeProviderDescription.pegaroute,
    ExchangeProviderDescription.pegarouteCex,
  ],
  forceDecentralizedProviders: false,
  coinSelection: const AllCoinSelection(),
);

void main() {
  late ThemeStore themeStore;

  setUpAll(() {
    S.current = const S();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    themeStore = ThemeStore()..sharedPreferences = await SharedPreferences.getInstance();
    getIt.registerSingleton<ThemeStore>(themeStore);
  });

  tearDown(() => getIt.unregister<ThemeStore>());

  testWidgets("Trocador keeps its settings arrow, subtitle and settings page", (tester) async {
    var viewModels = 0;
    getIt.registerFactory<TrocadorProvidersViewModel>(() {
      viewModels++;
      return _FakeTrocadorProvidersViewModel();
    });
    addTearDown(() => getIt.unregister<TrocadorProvidersViewModel>());

    final states = StreamController<SwapState>();
    addTearDown(states.close);
    final bloc = _MockSwapBloc();
    when(() => bloc.state).thenReturn(_inputState());
    when(() => bloc.rateCubit).thenReturn(_FakeRateCubit());
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    Widget app() => MaterialApp(
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale("en"),
      home: Scaffold(body: ProviderOptionsPage(bloc: bloc)),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    ListItemCheckboxWidget checkbox(String label) => tester.widget<ListItemCheckboxWidget>(
      find.byWidgetPredicate((widget) => widget is ListItemCheckboxWidget && widget.label == label),
    );

    final trocador = checkbox("Trocador");
    expect(trocador.showArrow, isTrue);
    expect(trocador.subtitle, S.current.manage_providers);
    expect(trocador.onTap, isNotNull);

    for (final title in ["ChangeNOW", ExchangeProviderDescription.jupiter.title]) {
      final other = checkbox(title);
      expect(other.showArrow, isFalse);
      expect(other.subtitle, isNull);
      expect(other.onTap, isNull);
    }
    expect(find.byType(ListItemSelectorWidget), findsNothing);

    final trocadorRow = find.byWidgetPredicate(
      (widget) => widget is ListItemCheckboxWidget && widget.label == "Trocador",
    );
    expect(
      find.descendant(of: trocadorRow, matching: find.byIcon(Icons.chevron_right)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: trocadorRow, matching: find.text(S.current.manage_providers)),
      findsOneWidget,
    );

    await tester.tap(find.text("Trocador"));
    await tester.pumpAndSettle();

    expect(find.byType(TrocadorProvidersSettings), findsOneWidget);
    expect(viewModels, 1);

    // a rebuild of the app rebuilds the open route
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.byType(TrocadorProvidersSettings), findsOneWidget);
    expect(viewModels, 1);
  });

  testWidgets("Pegaroute and Pegaroute CEX keep their arrows and open separate manage pages",
      (tester) async {
    getIt.registerSingleton<PegarouteProvidersViewModel>(
      PegarouteProvidersViewModel(_FakePegarouteSettings()),
    );
    addTearDown(() => getIt.unregister<PegarouteProvidersViewModel>());

    final states = StreamController<SwapState>();
    addTearDown(states.close);
    final bloc = _MockSwapBloc();
    when(() => bloc.rateCubit).thenReturn(_FakeRateCubit());
    when(() => bloc.state).thenReturn(_inputState());
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        locale: const Locale("en"),
        home: Scaffold(body: ProviderOptionsPage(bloc: bloc)),
      ),
    );
    await tester.pumpAndSettle();

    ListItemCheckboxWidget checkbox(String label) => tester.widget<ListItemCheckboxWidget>(
      find.byWidgetPredicate((widget) => widget is ListItemCheckboxWidget && widget.label == label),
    );

    final pegaroute = checkbox("Pegaroute");
    expect(pegaroute.showArrow, isTrue);
    expect(pegaroute.subtitle, S.current.manage_providers);
    expect(pegaroute.onTap, isNotNull);

    final pegarouteCex = checkbox("Pegaroute CEX");
    expect(pegarouteCex.showArrow, isTrue);
    expect(pegarouteCex.subtitle, S.current.manage_providers);
    expect(pegarouteCex.onTap, isNotNull);

    await tester.tap(find.text("Pegaroute"));
    await tester.pumpAndSettle();
    expect(find.byType(PegarouteProvidersSettings), findsOneWidget);
    expect(find.text("Instaswap"), findsOneWidget);
    expect(find.text("SwapSpace"), findsNothing);

    Navigator.of(tester.element(find.byType(PegarouteProvidersSettings))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text("Pegaroute CEX"));
    await tester.pumpAndSettle();
    expect(find.byType(PegarouteProvidersSettings), findsOneWidget);
    expect(find.text("SwapSpace"), findsOneWidget);
    expect(find.text("Instaswap"), findsNothing);
  });
}
