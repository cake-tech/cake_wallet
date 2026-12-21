import "dart:async";
import "dart:io";

import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_amount_box.dart";
import "package:cake_wallet/themes/theme_classes/light_theme.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter/material.dart";
import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockSwapBloc extends Mock implements SwapBloc {}

class _FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  _FakeMoneySettingsCubit()
    : super(
        const MoneySettingsState(
          bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
          displayMode: BalanceDisplayMode.fullBalance,
        ),
      );

  void showIsoCode() => emit(state.copyWith(showFiatIsoCode: true));
}

class _FakeWalletInfo extends Fake implements WalletInfo {
  @override
  String get name => "POL1";
}

Future<void> _loadFonts() async {
  final fonts = FontLoader("Wix Madefor Text");
  for (final weight in ["Regular", "Medium"]) {
    final bytes = File("assets/fonts/WixMadeforText-$weight.ttf").readAsBytesSync();
    fonts.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await fonts.load();
}

SwapInputState _inputState(SwapAmount depositAmount) => SwapInputState(
  hasSwapAll: true,
  memo: "",
  depositAmount: depositAmount,
  payoutAmount: SwapAmount(
    cryptoAmount: Money.zero(CryptoCurrency.maticpoly),
    fiatAmount: Money.zero(FiatCurrency.usd),
  ),
  source: InternalSwapSource(_FakeWalletInfo()),
  payoutAddress: null,
  isFixedRate: false,
  availableProviders: const [],
  enabledProviders: const [],
  forceDecentralizedProviders: false,
  coinSelection: const AllCoinSelection(),
);

Future<double> _allLabelScaleAfterMax(
  WidgetTester tester, {
  required Locale locale,
  required bool fiatInput,
  double width = 1080,
}) async {
  tester.view.physicalSize = Size(width, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  const usdt = CryptoCurrency.usdtPoly;
  final balance = Money.parse("5.1", usdt);
  final states = StreamController<SwapState>();
  addTearDown(states.close);
  var state = _inputState(
    SwapAmount(cryptoAmount: Money.zero(usdt), fiatAmount: Money.zero(FiatCurrency.usd)),
  );
  final bloc = _MockSwapBloc();
  when(() => bloc.state).thenAnswer((_) => state);
  when(() => bloc.stream).thenAnswer((_) => states.stream);
  when(() => bloc.spendingBalance).thenReturn(balance);
  when(() => bloc.fiat).thenReturn(FiatCurrency.usd);
  final moneySettings = _FakeMoneySettingsCubit();
  addTearDown(moneySettings.close);

  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      theme: LightTheme().themeData,
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      home: BlocProvider<MoneySettingsCubit>.value(
        value: moneySettings,
        child: BaseUnitScope(
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: SwapAmountBox(isReceiverCard: false, bloc: bloc),
            ),
          ),
        ),
      ),
    ),
  );
  if (fiatInput) {
    await tester.tap(find.bySemanticsLabel(S.current.switch_input_currency));
    await tester.pumpAndSettle();
  }
  final amountBox = find.ancestor(
    of: find.byKey(const ValueKey("swap_page_deposit_amount_field_key")),
    matching: find.byType(IntrinsicWidth),
  );
  final heightBefore = tester.getSize(amountBox).height;

  state = _inputState(
    SwapAmount(
      cryptoAmount: balance,
      fiatAmount: Money.parse("5.09", FiatCurrency.usd),
      isSwapAll: true,
    ),
  );
  states.add(state);
  await tester.pumpAndSettle();
  expect(find.text(r"$"), findsNothing);

  final overlay = find.ancestor(
    of: find.text(S.current.all),
    matching: find.byType(AnimatedOpacity),
  );
  expect(tester.widget<AnimatedOpacity>(overlay).opacity, 1);
  final label = find.descendant(of: overlay, matching: find.text(S.current.all));
  final paragraph = tester.renderObject<RenderParagraph>(label);
  expect(
    paragraph.size.width,
    greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity)),
  );
  final box = tester.getRect(amountBox);
  final shown = tester.getRect(label);
  expect(shown.left, greaterThanOrEqualTo(box.left));
  expect(shown.right, lessThanOrEqualTo(box.right + 0.01));
  expect(box.height, heightBefore);
  return shown.width / paragraph.size.width;
}

Future<_FakeMoneySettingsCubit> _pumpFiatInput(
  WidgetTester tester, {
  required Locale locale,
  required FiatCurrency fiat,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  const usdt = CryptoCurrency.usdtPoly;
  final states = StreamController<SwapState>();
  addTearDown(states.close);
  final state = _inputState(
    SwapAmount(cryptoAmount: Money.parse("12", usdt), fiatAmount: Money.parse("12", fiat)),
  );
  final bloc = _MockSwapBloc();
  when(() => bloc.state).thenReturn(state);
  when(() => bloc.stream).thenAnswer((_) => states.stream);
  when(() => bloc.spendingBalance).thenReturn(Money.parse("100", usdt));
  when(() => bloc.fiat).thenReturn(fiat);
  final moneySettings = _FakeMoneySettingsCubit();
  addTearDown(moneySettings.close);

  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      theme: LightTheme().themeData,
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      home: BlocProvider<MoneySettingsCubit>.value(
        key: UniqueKey(),
        value: moneySettings,
        child: BaseUnitScope(
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: SwapAmountBox(isReceiverCard: false, bloc: bloc),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.bySemanticsLabel(S.current.switch_input_currency));
  await tester.pumpAndSettle();
  return moneySettings;
}

final _amountBox = find.ancestor(
  of: find.byKey(const ValueKey("swap_page_deposit_amount_field_key")),
  matching: find.byType(IntrinsicWidth),
);

Rect _amountRow(WidgetTester tester) =>
    tester.getRect(find.ancestor(of: _amountBox, matching: find.byType(Row)).first);

double _gap(WidgetTester tester, Finder left, Finder right) =>
    tester.getRect(right).left - tester.getRect(left).right;

void main() {
  setUpAll(() async {
    S.current = const S();
    await _loadFonts();
  });

  testWidgets("Max shows the whole ALL label at full size over a shorter amount", (tester) async {
    final scale = await _allLabelScaleAfterMax(
      tester,
      locale: const Locale("en"),
      fiatInput: false,
    );
    expect(scale, closeTo(1, 0.001));
  });

  testWidgets("Max shrinks a translation too wide for the row instead of wrapping it", (
    tester,
  ) async {
    final scale = await _allLabelScaleAfterMax(
      tester,
      locale: const Locale("pl"),
      fiatInput: true,
      width: 960,
    );
    expect(scale, lessThan(1));
  });

  group("the fiat sign", () {
    testWidgets("sits against the amount, at the start of the row", (tester) async {
      await _pumpFiatInput(tester, locale: const Locale("en"), fiat: FiatCurrency.usd);
      final sign = find.text(r"$");

      expect(_gap(tester, sign, _amountBox), 0);
      expect(tester.getRect(sign).left, closeTo(_amountRow(tester).left, 0.01));
      expect(tester.widget<Text>(sign).style!.fontSize, 28);
    });

    testWidgets("stays on its English side, at the start of a right-to-left row", (tester) async {
      await _pumpFiatInput(tester, locale: const Locale("ar"), fiat: FiatCurrency.usd);

      expect(_gap(tester, find.text(r"$"), _amountBox), 0);
      expect(tester.getRect(_amountBox).right, closeTo(_amountRow(tester).right, 0.01));
    });

    testWidgets("goes after the amount for a currency written that way", (tester) async {
      for (final locale in const [Locale("en"), Locale("ar")]) {
        await _pumpFiatInput(tester, locale: locale, fiat: FiatCurrency.eur);

        expect(_gap(tester, _amountBox, find.text("€")), 4, reason: "$locale");
      }
    });

    testWidgets("becomes the ISO code in front of the amount", (tester) async {
      final moneySettings = await _pumpFiatInput(
        tester,
        locale: const Locale("en"),
        fiat: FiatCurrency.eur,
      );

      moneySettings.showIsoCode();
      await tester.pumpAndSettle();
      final code = find.text("EUR");

      expect(find.text("€"), findsNothing);
      expect(_gap(tester, code, _amountBox), 4);
      expect(tester.widget<Text>(code).style!.fontSize, 16);
    });
  });
}
