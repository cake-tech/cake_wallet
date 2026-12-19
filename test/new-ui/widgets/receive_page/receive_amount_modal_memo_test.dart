import "dart:async";

import "package:bloc_test/bloc_test.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/receive/receive_bloc.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_amount_modal.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cw_core/address_entry.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/receive_page_option.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class _MockReceiveBloc extends MockBloc<ReceiveEvent, ReceiveState> implements ReceiveBloc {}

class _FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  _FakeMoneySettingsCubit()
      : super(
          const MoneySettingsState(
            bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
            displayMode: BalanceDisplayMode.fullBalance,
          ),
        );
}

ReceiveLoaded _loaded({bool isLightning = true, String memo = ""}) => ReceiveLoaded(
      addressType: ReceivePageOption.mainnet,
      addressEntry: const AddressEntry(address: "user@cake.cash"),
      hasAddressList: false,
      hasAddressRotation: false,
      cryptoCurrency: isLightning ? CryptoCurrency.btcln : CryptoCurrency.btc,
      fiatCurrency: null,
      requestedAmount: null,
      requestedFiat: null,
      fiatEquivalent: null,
      lightningMemo: memo,
      isInfoboxDismissed: true,
      isFetchingInvoice: false,
      isSwitchingCurrency: false,
      isRotatingAddress: false,
      paymentUri: isLightning
          ? LightningPaymentRequest(address: "user@cake.cash", amount: "", lnURL: "lnurl1")
          : BitcoinURI(address: "bc1qtest", amount: ""),
    );

void main() {
  late bool registeredThemeStore;
  late _MockReceiveBloc bloc;
  late ReceiveLoaded state;

  setUpAll(() {
    registerFallbackValue(const AmountChanged(null));
    registeredThemeStore = !getIt.isRegistered<ThemeStore>();
    if (registeredThemeStore) {
      getIt.registerSingleton(ThemeStore());
    }
  });

  tearDownAll(() async {
    if (registeredThemeStore) {
      await getIt.unregister<ThemeStore>();
    }
  });

  setUp(() {
    bloc = _MockReceiveBloc();
    state = _loaded();
    when(() => bloc.hasTokens).thenReturn(false);
  });

  Future<void> openModal(WidgetTester tester, {Stream<ReceiveState>? states}) async {
    whenListen(bloc, states ?? const Stream<ReceiveState>.empty(), initialState: state);
    final settings = _FakeMoneySettingsCubit();
    addTearDown(settings.close);
    await tester.pumpWidget(
      BlocProvider<MoneySettingsCubit>.value(
        value: settings,
        child: BaseUnitScope(
          child: MaterialApp(
            localizationsDelegates: localizationDelegates,
            supportedLocales: S.delegate.supportedLocales,
            home: const Scaffold(),
          ),
        ),
      ),
    );
    unawaited(
      showMaterialModalBottomSheet<void>(
        context: tester.element(find.byType(Scaffold)),
        backgroundColor: Colors.transparent,
        builder: (_) =>
            ReceiveAmountModal(bloc: bloc, amountAtOpen: null, memoAtOpen: state.lightningMemo),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder amountField() => find.byType(TextField).first;

  Finder memoField() => find.byType(TextField).at(1);

  TextEditingValue memoValue(WidgetTester tester) =>
      tester.widget<TextField>(memoField()).controller!.value;

  String memoText(WidgetTester tester) => memoValue(tester).text;

  Future<void> tapContinue(WidgetTester tester) async {
    await tester.tap(find.text(S.current.continue_text));
    await tester.pumpAndSettle();
  }

  Future<void> composeMemo(WidgetTester tester, String text, {required int composingFrom}) async {
    await tester.showKeyboard(memoField());
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: TextRange(start: composingFrom, end: text.length),
      ),
    );
    await tester.pump();
  }

  AmountChanged submitted() =>
      verify(() => bloc.add(captureAny())).captured.single as AmountChanged;

  testWidgets("hands the memo typed under the amount to the bloc", (tester) async {
    await openModal(tester);

    expect(find.text(S.current.memo_optional), findsOneWidget);
    await tester.enterText(amountField(), "0.0001");
    await tester.enterText(memoField(), "Dinner");
    await tapContinue(tester);

    final event = submitted();
    expect(event.amount, Money.parse("0.0001", CryptoCurrency.btcln));
    expect(event.memo, "Dinner");
  });

  testWidgets("the memo field starts empty and an empty memo is passed on", (tester) async {
    await openModal(tester);

    expect(memoText(tester), isEmpty);
    await tester.enterText(amountField(), "0.0001");
    await tapContinue(tester);

    expect(submitted().memo, isEmpty);
  });

  testWidgets("Continue with nothing changed leaves the request alone", (tester) async {
    state = _loaded(memo: "Dinner").copyWith(
      requestedAmount: () => Money.parse("0.0001", CryptoCurrency.btcln),
    );

    await openModal(tester);
    await tapContinue(tester);

    verifyNever(() => bloc.add(any(that: isA<AmountChanged>())));
  });

  testWidgets("a price refresh while the sheet is open doesn't count as an edit", (tester) async {
    state = _loaded(isLightning: false).copyWith(
      fiatCurrency: () => FiatCurrency.usd,
      requestedAmount: () => Money.parse("0.0002", CryptoCurrency.btc),
      fiatEquivalent: () => Money.parse("10", FiatCurrency.usd),
    );
    final states = StreamController<ReceiveState>();
    addTearDown(states.close);

    await openModal(tester, states: states.stream);
    states.add(state.copyWith(fiatEquivalent: () => Money.parse("10.05", FiatCurrency.usd)));
    await tester.pumpAndSettle();
    await tapContinue(tester);

    verifyNever(() => bloc.add(any(that: isA<AmountChanged>())));
  });

  testWidgets("reopening shows the memo entered last time", (tester) async {
    state = _loaded(memo: "Dinner");

    await openModal(tester);

    expect(memoText(tester), "Dinner");
  });

  testWidgets("a typed memo survives switching the input currency", (tester) async {
    final states = StreamController<ReceiveState>();
    addTearDown(states.close);
    await openModal(tester, states: states.stream);
    await tester.enterText(memoField(), "Dinner");

    states.add(state.copyWith(fiatCurrency: () => FiatCurrency.usd));
    await tester.pumpAndSettle();

    expect(find.text("USD"), findsOneWidget);
    expect(memoText(tester), "Dinner");
  });

  testWidgets("the memo is cut at 120 bytes, never inside a character", (tester) async {
    await openModal(tester);

    await tester.enterText(memoField(), "a" * 120);
    expect(memoText(tester), "a" * 120);

    await tester.enterText(memoField(), "a" * 125);
    expect(memoText(tester), "a" * 120);

    await tester.enterText(memoField(), "é" * 61);
    expect(memoText(tester), "é" * 60);

    await tester.enterText(memoField(), "a${"👍🏽" * 15}");
    expect(memoText(tester), "a${"👍🏽" * 14}");
  });

  testWidgets("typing into a full memo is refused and keeps the cursor", (tester) async {
    await openModal(tester);
    await tester.enterText(memoField(), "a" * 120);

    tester.testTextInput.updateEditingValue(
      TextEditingValue(text: "X${"a" * 120}", selection: const TextSelection.collapsed(offset: 1)),
    );
    await tester.pump();

    expect(memoText(tester), "a" * 120);
    expect(memoValue(tester).selection, const TextSelection.collapsed(offset: 120));
  });

  testWidgets(
    "a memo the keyboard is still composing is cut when Continue is tapped",
    (tester) async {
      await openModal(tester);
      await tester.enterText(amountField(), "0.0001");

      await composeMemo(tester, "a" * 125, composingFrom: 120);
      expect(memoText(tester), "a" * 125);
      await tapContinue(tester);

      expect(submitted().memo, "a" * 120);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    "a memo being composed stops at 120 bytes right away",
    (tester) async {
      await openModal(tester);

      await composeMemo(tester, "a" * 125, composingFrom: 120);

      expect(memoText(tester), "a" * 120);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets("the memo keyboard has a Done key", (tester) async {
    await openModal(tester);

    expect(tester.widget<TextField>(memoField()).textInputAction, TextInputAction.done);
  });

  testWidgets("scrolling a long memo neither moves nor closes the sheet", (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(400, 812) * 2;
    addTearDown(tester.view.reset);
    state = _loaded(memo: List.generate(24, (i) => "w$i").join(" ").padRight(118, "x"));
    await openModal(tester);
    final memoScroll = tester
        .state<ScrollableState>(
          find.descendant(of: memoField(), matching: find.byType(Scrollable)).first,
        )
        .position;
    memoScroll.jumpTo(memoScroll.maxScrollExtent);
    await tester.pump();
    final title = find.text(S.current.set_amount);
    final titleTop = tester.getTopLeft(title).dy;

    final drag = await tester.startGesture(tester.getCenter(memoField()));
    for (var i = 0; i < 40; i++) {
      await drag.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.getTopLeft(title).dy, titleTop);
    await drag.up();
    await tester.pumpAndSettle();

    expect(find.byType(ReceiveAmountModal), findsOneWidget);
  });

  testWidgets("other wallets get no memo field", (tester) async {
    state = _loaded(isLightning: false);

    await openModal(tester);

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text(S.current.memo_optional), findsNothing);
    await tester.enterText(amountField(), "0.0001");
    await tapContinue(tester);

    expect(submitted().memo, isEmpty);
  });
}
