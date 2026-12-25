import "dart:async";

import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_amount_modal.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_list_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class _MockWalletAddressListViewModel extends Mock implements WalletAddressListViewModel {}

class _FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  _FakeMoneySettingsCubit()
    : super(
        const MoneySettingsState(
          bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
          displayMode: BalanceDisplayMode.fullBalance,
        ),
      );
}

final _defaultAmount = Money.parse("0.0001", CryptoCurrency.btcln);

void main() {
  late bool registeredThemeStore;
  late _MockWalletAddressListViewModel viewModel;

  setUpAll(() {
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
    viewModel = _MockWalletAddressListViewModel();
    when(() => viewModel.selectedCurrency).thenReturn(CryptoCurrency.btcln);
    when(() => viewModel.amount).thenReturn(null);
    when(() => viewModel.hasTokensList).thenReturn(false);
    when(() => viewModel.isLightning).thenReturn(true);
    when(() => viewModel.lightningMemo).thenReturn("");
  });

  Future<void> openModal(WidgetTester tester) async {
    final moneySettings = _FakeMoneySettingsCubit();
    addTearDown(moneySettings.close);
    // Above MaterialApp so the bottom sheet's route can read it too.
    await tester.pumpWidget(
      BlocProvider<MoneySettingsCubit>.value(
        value: moneySettings,
        child: MaterialApp(
          localizationsDelegates: localizationDelegates,
          supportedLocales: S.delegate.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );
    unawaited(
      showMaterialModalBottomSheet<void>(
        context: tester.element(find.byType(Scaffold)),
        backgroundColor: Colors.transparent,
        builder: (_) =>
            ReceiveAmountModal(walletAddressListViewModel: viewModel, onSubmitted: (_) {}),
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

  testWidgets("hands the memo typed under the amount to the view model", (tester) async {
    await openModal(tester);

    expect(find.text(S.current.memo_optional), findsOneWidget);
    await tester.enterText(amountField(), "0.0001");
    await tester.enterText(memoField(), "Dinner");
    await tapContinue(tester);

    verify(() => viewModel.changeAmount(_defaultAmount, memo: "Dinner")).called(1);
  });

  testWidgets("the memo field starts empty and an empty memo is passed on", (tester) async {
    await openModal(tester);

    expect(memoText(tester), isEmpty);
    await tester.enterText(amountField(), "0.0001");
    await tapContinue(tester);

    verify(() => viewModel.changeAmount(_defaultAmount, memo: "")).called(1);
  });

  testWidgets("reopening shows the memo entered last time", (tester) async {
    when(() => viewModel.lightningMemo).thenReturn("Dinner");

    await openModal(tester);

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

      verify(() => viewModel.changeAmount(_defaultAmount, memo: "a" * 120)).called(1);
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
    when(() => viewModel.lightningMemo)
        .thenReturn(List.generate(24, (i) => "w$i").join(" ").padRight(118, "x"));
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
    when(() => viewModel.isLightning).thenReturn(false);
    when(() => viewModel.selectedCurrency).thenReturn(CryptoCurrency.btc);

    await openModal(tester);

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text(S.current.memo_optional), findsNothing);
    await tester.enterText(amountField(), "0.0001");
    await tapContinue(tester);

    verify(
      () => viewModel.changeAmount(Money.parse("0.0001", CryptoCurrency.btc), memo: ""),
    ).called(1);
    verifyNever(() => viewModel.lightningMemo);
  });
}
