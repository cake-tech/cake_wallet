import "dart:async";

import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/rates/rate_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_options_page.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_selector_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_toggle_widget.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_control_wallet.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockSwapBloc extends Mock implements SwapBloc {}

class _FakeWallet extends Fake implements WalletBase {}

class _FakeCoinControlWallet extends Fake implements WalletBase, CoinControlWallet {}

class _FakeWalletInfo extends Fake implements WalletInfo {}

class _FakeRateCubit extends Fake implements RateCubit {
  _FakeRateCubit(this.modes);

  final Set<ConfidentialMode> modes;

  @override
  bool supportsConfidentialMode(ExchangeProviderDescription provider, ConfidentialMode mode) =>
      modes.contains(mode);
}

SwapInputState _inputState({
  bool forceDecentralizedProviders = false,
  ConfidentialMode confidentialMode = ConfidentialMode.standard,
  SwapSource source = const ExternalSwapSource(""),
}) => SwapInputState(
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
  source: source,
  payoutAddress: null,
  isFixedRate: false,
  availableProviders: const [ExchangeProviderDescription.changeNow],
  enabledProviders: const [],
  forceDecentralizedProviders: forceDecentralizedProviders,
  coinSelection: const AllCoinSelection(),
  confidentialMode: confidentialMode,
);

_MockSwapBloc _mockBloc(
  SwapInputState state, {
  Set<ConfidentialMode> modes = const {ConfidentialMode.standard},
  WalletBase? wallet,
}) {
  final states = StreamController<SwapState>();
  addTearDown(states.close);
  final bloc = _MockSwapBloc();
  when(() => bloc.state).thenReturn(state);
  when(() => bloc.stream).thenAnswer((_) => states.stream);
  when(() => bloc.fiat).thenReturn(FiatCurrency.usd);
  when(() => bloc.wallet).thenReturn(wallet ?? _FakeWallet());
  when(() => bloc.rateCubit).thenReturn(_FakeRateCubit(modes));
  return bloc;
}

Future<void> _pump(WidgetTester tester, _MockSwapBloc bloc) async {
  // a small phone
  tester.view.physicalSize = const Size(640, 1136);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale("en"),
      home: Scaffold(body: SwapOptionsPage(bloc: bloc)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _toggle(String label) => find.byWidgetPredicate(
  (widget) => widget is ListItemToggleWidget && widget.label == label,
);

final _modeSelector = find.byWidgetPredicate(
  (widget) => widget is ListItemSelectorWidget && widget.label == S.current.confidentiality,
);

void main() {
  setUpAll(() {
    S.current = const S();
    registerFallbackValue(ForceDecentralizedExchangesToggled());
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    getIt.registerSingleton<ThemeStore>(
      ThemeStore()..sharedPreferences = await SharedPreferences.getInstance(),
    );
  });

  tearDown(() => getIt.unregister<ThemeStore>());

  testWidgets("decentralized only sits between fixed rate and the refund address", (tester) async {
    await _pump(tester, _mockBloc(_inputState()));

    final fixedRate = tester.getTopLeft(_toggle(S.current.fixed_rate)).dy;
    final decentralizedOnly = tester.getTopLeft(_toggle(S.current.decentralized_only)).dy;
    final refund = tester
        .getTopLeft(
          find.byWidgetPredicate(
            (widget) =>
                widget is ListItemRegularRowWidget && widget.label == S.current.set_refund_address,
          ),
        )
        .dy;

    expect(fixedRate, lessThan(decentralizedOnly));
    expect(decentralizedOnly, lessThan(refund));
  });

  testWidgets("tapping decentralized only toggles it once", (tester) async {
    final bloc = _mockBloc(_inputState());
    await _pump(tester, bloc);

    await tester.tap(_toggle(S.current.decentralized_only));
    await tester.pump();

    verify(() => bloc.add(any(that: isA<ForceDecentralizedExchangesToggled>()))).called(1);
  });

  testWidgets("decentralized only shows the value of the swap", (tester) async {
    for (final value in [false, true]) {
      await _pump(tester, _mockBloc(_inputState(forceDecentralizedProviders: value)));

      expect(
        tester.widget<ListItemToggleWidget>(_toggle(S.current.decentralized_only)).value,
        value,
      );
    }
  });

  testWidgets("confidentiality is hidden while every provider only does standard swaps",
      (tester) async {
    await _pump(tester, _mockBloc(_inputState()));

    expect(_modeSelector, findsNothing);
  });

  testWidgets("confidentiality offers the modes a provider supports", (tester) async {
    final bloc = _mockBloc(
      _inputState(),
      modes: const {ConfidentialMode.standard, ConfidentialMode.private},
    );
    await _pump(tester, bloc);

    expect(
      tester.widget<ListItemSelectorWidget>(_modeSelector).options,
      [S.current.standard],
    );

    await tester.tap(_modeSelector);
    await tester.pumpAndSettle();
    expect(find.text("ZK"), findsNothing);

    await tester.tap(find.text(S.current.confidentiality_private));
    await tester.pumpAndSettle();

    verify(
      () => bloc.add(
        any(
          that: isA<ConfidentialModeChanged>().having(
            (event) => event.mode,
            "mode",
            ConfidentialMode.private,
          ),
        ),
      ),
    ).called(1);
  });

  testWidgets("a saved mode that no provider supports can be changed back", (tester) async {
    final bloc = _mockBloc(_inputState(confidentialMode: ConfidentialMode.zk));
    await _pump(tester, bloc);

    expect(tester.widget<ListItemSelectorWidget>(_modeSelector).options, ["ZK"]);

    await tester.tap(_modeSelector);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.standard));
    await tester.pumpAndSettle();

    verify(
      () => bloc.add(
        any(
          that: isA<ConfidentialModeChanged>().having(
            (event) => event.mode,
            "mode",
            ConfidentialMode.standard,
          ),
        ),
      ),
    ).called(1);
  });

  testWidgets("the page scrolls to its last row on a small phone", (tester) async {
    await _pump(
      tester,
      _mockBloc(
        _inputState(source: InternalSwapSource(_FakeWalletInfo())),
        modes: ConfidentialMode.values.toSet(),
        wallet: _FakeCoinControlWallet(),
      ),
    );

    expect(_modeSelector, findsOneWidget);
    expect(find.text("Coin Control"), findsOneWidget);

    final lastRow = find.text(S.current.change_fiat_currency);
    await tester.scrollUntilVisible(lastRow, 50, scrollable: find.byType(Scrollable).first);
    expect(tester.getBottomLeft(lastRow).dy, lessThan(568));
  });
}
