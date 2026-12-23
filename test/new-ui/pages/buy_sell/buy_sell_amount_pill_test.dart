import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/pages/buy_sell/buy_sell_amount_page.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/themes/theme_classes/light_theme.dart";
import "package:cw_core/amount/money.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";

class _FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  _FakeMoneySettingsCubit()
      : super(
          const MoneySettingsState(
            bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
            displayMode: BalanceDisplayMode.availableBalance,
          ),
        );

  void showIsoCode() => emit(state.copyWith(showFiatIsoCode: true));
}

void main() {
  late bool registeredThemeStore;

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

  Future<_FakeMoneySettingsCubit> pumpPill(
    WidgetTester tester,
    Money amount, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    final moneySettings = _FakeMoneySettingsCubit();
    addTearDown(moneySettings.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: LightTheme().themeData,
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: BlocProvider<MoneySettingsCubit>.value(
          key: UniqueKey(),
          value: moneySettings,
          child: BaseUnitScope(
            child: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: Center(
                  child: BuySellAmountPill(amount: amount, onTap: () {}, isLoading: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return moneySettings;
  }

  double gapBetween(WidgetTester tester, Finder left, Finder right) =>
      tester.getRect(right).left - tester.getRect(left).right;

  final number = find.byType(MoneyText);

  testWidgets("puts the sign against the amount on its English side", (tester) async {
    for (final direction in TextDirection.values) {
      await pumpPill(tester, Money.parse("12", FiatCurrency.usd), direction: direction);
      expect(gapBetween(tester, find.text(r"$"), number), 0, reason: "$direction");

      await pumpPill(tester, Money.parse("12", FiatCurrency.eur), direction: direction);
      expect(gapBetween(tester, number, find.text("€")), 4, reason: "$direction");
    }
  });

  testWidgets("moves the sign when the currency format changes", (tester) async {
    final moneySettings = await pumpPill(tester, Money.parse("12", FiatCurrency.eur));

    moneySettings.showIsoCode();
    await tester.pump();

    expect(find.text("€"), findsNothing);
    expect(gapBetween(tester, find.text("EUR"), number), 4);
  });
}
