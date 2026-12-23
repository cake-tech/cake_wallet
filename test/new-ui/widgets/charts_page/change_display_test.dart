import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/model/charts/util/price_change_data.dart";
import "package:cake_wallet/new-ui/model/charts/util/price_change_direction.dart";
import "package:cake_wallet/new-ui/widgets/charts_page/change_display.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/amount/money.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

String ltr(String amount) => "\u2066$amount\u2069";

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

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
  late bool registeredAppStore;

  setUpAll(() {
    registeredAppStore = !getIt.isRegistered<AppStore>();
    if (registeredAppStore) {
      final settingsStore = _MockSettingsStore();
      when(() => settingsStore.languageCode).thenReturn("en");
      final appStore = _MockAppStore();
      when(() => appStore.settingsStore).thenReturn(settingsStore);
      getIt.registerSingleton<AppStore>(appStore);
    }
  });

  tearDownAll(() async {
    if (registeredAppStore) {
      await getIt.unregister<AppStore>();
    }
  });

  testWidgets("redraws the change when the currency format changes", (tester) async {
    final moneySettings = _FakeMoneySettingsCubit();
    addTearDown(moneySettings.close);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<MoneySettingsCubit>.value(
          value: moneySettings,
          child: BaseUnitScope(
            child: Scaffold(
              body: ChangeDisplay(
                fiatCurrency: FiatCurrency.eur,
                changeData: PriceChangeData(
                  direction: PriceChangeDirection.up,
                  amount: Money.parse("1.5", FiatCurrency.eur),
                  percentage: "2.5",
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text(ltr("+1.5 €")), findsOneWidget);

    moneySettings.showIsoCode();
    await tester.pump();

    expect(find.text(ltr("+EUR 1.5")), findsOneWidget);
  });
}
