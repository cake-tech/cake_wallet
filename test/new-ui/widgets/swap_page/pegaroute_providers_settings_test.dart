import "dart:async";

import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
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
import "package:cake_wallet/src/widgets/new_list_row/list_item_checkbox_widget.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/view_model/settings/pegaroute_providers_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" hide when;
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockSwapBloc extends Mock implements SwapBloc {}

class _MockRateCubit extends Mock implements RateCubit {}

class _PegarouteSettings extends Fake implements SettingsStore {
  _PegarouteSettings() {
    pegarouteProviderStates = ObservableMap.of({
      for (final provider in pegarouteAllRouteProviders) provider: true,
    });
  }

  @override
  late ObservableMap<String, bool> pegarouteProviderStates;

  @override
  Future<void> setPegarouteProviderState(String providerName, bool state) {
    pegarouteProviderStates[providerName] = state;
    return Future.value();
  }
}

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    localizationsDelegates: localizationDelegates,
    supportedLocales: S.delegate.supportedLocales,
    locale: const Locale("en"),
    home: Scaffold(body: child),
  ),
);

SwapInputState _inputState() => SwapInputState(
  hasSwapAll: false,
  memo: "",
  depositAmount: SwapAmount(
    cryptoAmount: Money.zero(CryptoCurrency.btc),
    fiatAmount: Money.zero(FiatCurrency.usd),
  ),
  payoutAmount: SwapAmount(
    cryptoAmount: Money.zero(CryptoCurrency.eth),
    fiatAmount: Money.zero(FiatCurrency.usd),
  ),
  source: const ExternalSwapSource(""),
  payoutAddress: null,
  isFixedRate: false,
  availableProviders: const [ExchangeProviderDescription.pegaroute],
  enabledProviders: const [ExchangeProviderDescription.pegaroute],
  forceDecentralizedProviders: false,
  coinSelection: const AllCoinSelection(),
);

void main() {
  late ThemeStore themeStore;

  setUpAll(() {
    S.current = const S();
    registerFallbackValue(ExchangeProviderDescription.changeNow);
    registerFallbackValue(ConfidentialMode.standard);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    themeStore = ThemeStore()..sharedPreferences = await SharedPreferences.getInstance();
    getIt.registerSingleton<ThemeStore>(themeStore);
  });

  tearDown(() => getIt.unregister<ThemeStore>());

  test("persists provider toggles through SettingsStore", () {
    final store = _PegarouteSettings();
    final viewModel = PegarouteProvidersViewModel(store);

    viewModel.toggleProviderState("instaswap");

    expect(store.pegarouteProviderStates["instaswap"], isFalse);

    final reloaded = PegarouteProvidersViewModel(store);
    expect(reloaded.providerStates["instaswap"], isFalse);
  });

  testWidgets("settings page toggles the decentralised providers and shows no privacy controls", (
    tester,
  ) async {
    final store = _PegarouteSettings();
    final viewModel = PegarouteProvidersViewModel(store);
    await _pump(tester, PegarouteProvidersSettings(pegarouteProvidersViewModel: viewModel));
    await tester.pumpAndSettle();

    expect(find.text("Standard"), findsNothing);
    expect(find.text("Private"), findsNothing);
    expect(find.text("ZK"), findsNothing);
    expect(find.textContaining("Only Instaswap"), findsNothing);
    expect(find.text("Instaswap"), findsOneWidget);
    expect(find.text("OpenOcean"), findsOneWidget);
    expect(find.text("SwapSpace"), findsNothing);

    await tester.tap(find.text("Instaswap"));
    await tester.pump();
    expect(viewModel.providerStates["instaswap"], isFalse);
  });

  testWidgets("CEX settings page lists only SwapSpace and persists its toggle", (tester) async {
    final store = _PegarouteSettings();
    final viewModel = PegarouteProvidersViewModel(store);
    await _pump(
      tester,
      PegarouteProvidersSettings(
        pegarouteProvidersViewModel: viewModel,
        providerLabels: pegarouteCexProviderLabels,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("SwapSpace"), findsOneWidget);
    expect(find.text("Instaswap"), findsNothing);
    expect(find.text("THORChain"), findsNothing);
    expect(find.text("Maya"), findsNothing);
    expect(find.text("Squid"), findsNothing);
    expect(find.text("OpenOcean"), findsNothing);

    await tester.tap(find.text("SwapSpace"));
    await tester.pump();
    expect(viewModel.providerStates["swapspace"], isFalse);
    expect(store.pegarouteProviderStates["swapspace"], isFalse);
  });

  testWidgets("decentralised Pegaroute row opens its settings page", (tester) async {
    final store = _PegarouteSettings();
    getIt.registerSingleton<PegarouteProvidersViewModel>(PegarouteProvidersViewModel(store));
    addTearDown(() => getIt.unregister<PegarouteProvidersViewModel>());

    final states = StreamController<SwapState>();
    addTearDown(states.close);
    final bloc = _MockSwapBloc();
    final rateCubit = _MockRateCubit();
    when(() => rateCubit.supportsConfidentialMode(any(), any())).thenReturn(true);
    when(() => bloc.rateCubit).thenReturn(rateCubit);
    when(() => bloc.state).thenReturn(_inputState());
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await _pump(tester, ProviderOptionsPage(bloc: bloc));
    await tester.pumpAndSettle();

    final row = find.byWidgetPredicate(
      (widget) => widget is ListItemCheckboxWidget && widget.label == "Pegaroute",
    );
    final checkbox = tester.widget<ListItemCheckboxWidget>(row);
    expect(checkbox.showArrow, isTrue);
    expect(checkbox.subtitle, S.current.manage_providers);
    expect(checkbox.onTap, isNotNull);
    expect(find.descendant(of: row, matching: find.byIcon(Icons.chevron_right)), findsOneWidget);

    await tester.tap(find.text("Pegaroute"));
    await tester.pumpAndSettle();

    expect(find.byType(PegarouteProvidersSettings), findsOneWidget);
  });
}
