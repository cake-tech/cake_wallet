import "package:cake_wallet/cake_pay/src/widgets/enter_amount_widget.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  testWidgets("shows the sign in front of the typed amount for every currency", (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final gaps = <double>{};
    for (final isoCode in [false, true]) {
      for (final direction in TextDirection.values) {
        for (final currency in [FiatCurrency.usd, FiatCurrency.eur, FiatCurrency.idr]) {
          final controller = TextEditingController(text: "12.34");
          final focusNode = FocusNode();
          addTearDown(controller.dispose);
          addTearDown(focusNode.dispose);

          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: localizationDelegates,
              supportedLocales: S.delegate.supportedLocales,
              home: BaseUnit(
                state: MoneySettingsState(
                  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
                  displayMode: BalanceDisplayMode.fullBalance,
                  showFiatIsoCode: isoCode,
                ),
                child: Directionality(
                  textDirection: direction,
                  child: Scaffold(
                    body: EnterAmountWidget(
                      minValue: "5",
                      maxValue: "100",
                      fiatCurrency: currency,
                      amountFieldFocus: focusNode,
                      amountController: controller,
                      onAmountChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );

          final reason = "${currency.title}, $direction, isoCode: $isoCode";
          final sign = find.text(currency.signAsPrefixFor(isoCode: isoCode));
          final signRight = tester.getTopRight(sign).dx;
          final amountLeft = tester.getTopLeft(find.byType(EditableText)).dx;

          expect(amountLeft, greaterThanOrEqualTo(signRight), reason: reason);
          expect(
            find.textContaining(currency.formatFor("100", isoCode: isoCode)),
            findsOneWidget,
            reason: reason,
          );
          gaps.add(amountLeft - signRight);
        }
      }
    }

    expect(gaps, hasLength(1));
  });
}
