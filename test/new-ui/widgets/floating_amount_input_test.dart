import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/widgets/floating_amount_input.dart";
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
  Future<_FakeMoneySettingsCubit> pumpInput(
    WidgetTester tester,
    FiatCurrency currency, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    final moneySettings = _FakeMoneySettingsCubit();
    addTearDown(moneySettings.close);
    final controller = TextEditingController(text: "12");
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<MoneySettingsCubit>.value(
          value: moneySettings,
          child: BaseUnitScope(
            child: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: FloatingAmountInput(currency: currency, controller: controller),
              ),
            ),
          ),
        ),
      ),
    );
    return moneySettings;
  }

  double gapBetween(WidgetTester tester, Finder left, Finder right) =>
      tester.getTopLeft(right).dx - tester.getTopRight(left).dx;

  testWidgets("puts a sign ending in neither a letter nor a dot against the amount",
      (tester) async {
    Future<double> gapAfterSign(
      FiatCurrency currency, {
      TextDirection direction = TextDirection.ltr,
    }) async {
      await pumpInput(tester, currency, direction: direction);

      return gapBetween(tester, find.text(currency.symbolSign), find.byType(EditableText));
    }

    expect(await gapAfterSign(FiatCurrency.usd), 0);
    expect(await gapAfterSign(FiatCurrency.idr), greaterThan(0));
    expect(await gapAfterSign(FiatCurrency.usd, direction: TextDirection.rtl), 0);
  });

  testWidgets("puts a sign that goes after the number behind the amount", (tester) async {
    for (final direction in TextDirection.values) {
      await pumpInput(tester, FiatCurrency.eur, direction: direction);

      expect(
        gapBetween(tester, find.byType(EditableText), find.text("€")),
        greaterThan(0),
        reason: "$direction",
      );
    }
  });

  testWidgets("redraws the sign on its side when the currency format changes", (tester) async {
    final moneySettings = await pumpInput(tester, FiatCurrency.eur);
    expect(gapBetween(tester, find.byType(EditableText), find.text("€")), greaterThan(0));

    moneySettings.showIsoCode();
    await tester.pump();

    expect(find.text("€"), findsNothing);
    expect(gapBetween(tester, find.text("EUR"), find.byType(EditableText)), greaterThan(0));
  });
}
