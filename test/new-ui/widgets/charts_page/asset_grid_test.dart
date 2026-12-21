import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/charts/charts_bloc.dart";
import "package:cake_wallet/new-ui/widgets/charts_page/asset_grid.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/themes/theme_classes/light_theme.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockChartsBloc extends Mock implements ChartsBloc {}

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

  Future<_FakeMoneySettingsCubit> pumpCard(
    WidgetTester tester,
    FiatCurrency fiatCurrency, {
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
                  child: SizedBox(
                    width: 300,
                    child: ChartsAssetCard(
                      bloc: _MockChartsBloc(),
                      currency: CryptoCurrency.btc,
                      price: "...",
                      fiatCurrency: fiatCurrency,
                      favorite: false,
                      isSingleCurrency: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return moneySettings;
  }

  double gapBetween(WidgetTester tester, String left, String right) =>
      tester.getRect(find.text(right)).left - tester.getRect(find.text(left)).right;

  testWidgets("puts the sign beside the price on its English side", (tester) async {
    for (final direction in TextDirection.values) {
      await pumpCard(tester, FiatCurrency.usd, direction: direction);
      expect(gapBetween(tester, r"$", "..."), 0, reason: "$direction");

      await pumpCard(tester, FiatCurrency.eur, direction: direction);
      expect(gapBetween(tester, "...", "€"), 4, reason: "$direction");
    }
  });

  testWidgets("moves the sign when the currency format changes", (tester) async {
    final moneySettings = await pumpCard(tester, FiatCurrency.eur);

    moneySettings.showIsoCode();
    await tester.pump();

    expect(find.text("€"), findsNothing);
    expect(gapBetween(tester, "EUR", "..."), 4);
  });
}
