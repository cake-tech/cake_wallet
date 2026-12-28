import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/widgets/charts_page/price_header.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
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
  Future<_FakeMoneySettingsCubit> pumpHeader(
    WidgetTester tester,
    FiatCurrency currency, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    final moneySettings = _FakeMoneySettingsCubit();
    addTearDown(moneySettings.close);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<MoneySettingsCubit>.value(
          value: moneySettings,
          child: BaseUnitScope(
            child: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: ChartViewPriceHeader(price: "...", fiatCurrency: currency, highlight: false),
              ),
            ),
          ),
        ),
      ),
    );
    return moneySettings;
  }

  double gapBetween(WidgetTester tester, String left, String right) =>
      tester.getTopLeft(find.text(right)).dx - tester.getTopRight(find.text(left)).dx;

  testWidgets("puts a sign ending in neither a letter nor a dot against the price", (tester) async {
    await pumpHeader(tester, FiatCurrency.usd);
    expect(gapBetween(tester, r"$", "..."), 0);

    await pumpHeader(tester, FiatCurrency.idr);
    expect(gapBetween(tester, "Rp", "..."), greaterThan(0));

    await pumpHeader(tester, FiatCurrency.eur);
    expect(gapBetween(tester, "...", "€"), greaterThan(0));
  });

  testWidgets("keeps the sign on its English side in a right-to-left UI", (tester) async {
    await pumpHeader(tester, FiatCurrency.usd, direction: TextDirection.rtl);
    expect(gapBetween(tester, r"$", "..."), 0);

    await pumpHeader(tester, FiatCurrency.eur, direction: TextDirection.rtl);
    expect(gapBetween(tester, "...", "€"), greaterThan(0));
  });

  testWidgets("redraws the sign on its side when the currency format changes", (tester) async {
    final moneySettings = await pumpHeader(tester, FiatCurrency.eur);
    expect(gapBetween(tester, "...", "€"), greaterThan(0));

    moneySettings.showIsoCode();
    await tester.pump();

    expect(find.text("€"), findsNothing);
    expect(gapBetween(tester, "EUR", "..."), greaterThan(0));
  });
}
