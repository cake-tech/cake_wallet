import "dart:async";

import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_options_page.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_toggle_widget.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_base.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockSwapBloc extends Mock implements SwapBloc {}

class _FakeWallet extends Fake implements WalletBase {}

SwapInputState _inputState({bool forceDecentralizedProviders = false}) => SwapInputState(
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
  availableProviders: const [],
  enabledProviders: const [],
  forceDecentralizedProviders: forceDecentralizedProviders,
  coinSelection: const AllCoinSelection(),
);

_MockSwapBloc _mockBloc(SwapInputState state) {
  final states = StreamController<SwapState>();
  addTearDown(states.close);
  final bloc = _MockSwapBloc();
  when(() => bloc.state).thenReturn(state);
  when(() => bloc.stream).thenAnswer((_) => states.stream);
  when(() => bloc.fiat).thenReturn(FiatCurrency.usd);
  when(() => bloc.wallet).thenReturn(_FakeWallet());
  return bloc;
}

Future<void> _pump(WidgetTester tester, _MockSwapBloc bloc) async {
  // a small phone, the page does not scroll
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
}
