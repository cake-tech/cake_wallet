import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text_field.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";

class FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  FakeMoneySettingsCubit(super.initialState);

  void setState(MoneySettingsState state) => emit(state);
}

const _bitcoinMode = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
  displayMode: BalanceDisplayMode.fullBalance,
);

const _satoshiMode = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.satoshi,
  displayMode: BalanceDisplayMode.fullBalance,
);

const _hiddenBitcoinMode = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
  displayMode: BalanceDisplayMode.hiddenBalance,
);

final _btcHalf = Money.fromInt(50000000, CryptoCurrency.btc); // 0.5 BTC
final _btcFull = Money.fromInt(12345678, CryptoCurrency.btc); // 0.12345678 BTC
final _xmrHalf = Money.fromInt(500000000000, CryptoCurrency.xmr); // 0.5 XMR

FakeMoneySettingsCubit _cubit(MoneySettingsState state) {
  final cubit = FakeMoneySettingsCubit(state);
  addTearDown(cubit.close);
  return cubit;
}

Future<FakeMoneySettingsCubit> _pump(
  WidgetTester tester,
  Widget child,
  MoneySettingsState state, {
  FakeMoneySettingsCubit? cubit,
}) async {
  final settings = cubit ?? _cubit(state);

  await tester.pumpWidget(
    MaterialApp(
      home: BlocProvider<MoneySettingsCubit>.value(
        value: settings,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );

  return settings;
}

TextField _textField(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField));

void main() {
  setUpAll(() => S.current = const S());

  group("initial rendering", () {
    testWidgets("BTC in bitcoin mode is shown as a decimal amount", (tester) async {
      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, initialAmount: _btcHalf),
        _bitcoinMode,
      );

      expect(find.text("0.5"), findsOneWidget);
    });

    testWidgets("BTC in satoshi mode is shown as base units", (tester) async {
      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, initialAmount: _btcHalf),
        _satoshiMode,
      );

      expect(find.text("50000000"), findsOneWidget);
    });

    testWidgets("a non-BTC currency ignores the satoshi setting", (tester) async {
      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.xmr, initialAmount: _xmrHalf),
        _satoshiMode,
      );

      expect(find.text("0.5"), findsOneWidget);
    });

    testWidgets("hidden balance mode does not mask or disable the field", (tester) async {
      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, initialAmount: _btcHalf),
        _hiddenBitcoinMode,
      );

      expect(find.text("0.5"), findsOneWidget);
      expect(find.text("●●●●●●"), findsNothing);
      expect(_textField(tester).enabled, isNot(false));
    });
  });

  group("user input", () {
    testWidgets("decimal input in bitcoin mode parses to the right Money", (tester) async {
      final changes = <Money?>[];
      await _pump(
        tester,
        MoneyTextField(
          currency: CryptoCurrency.btc,
          initialAmount: _btcHalf,
          onChanged: changes.add,
        ),
        _bitcoinMode,
      );

      await tester.enterText(find.byType(TextField), "0.25");
      await tester.pump();

      expect(changes.last, Money.fromInt(25000000, CryptoCurrency.btc));
      expect(find.text("0.25"), findsOneWidget);
    });

    testWidgets("base-unit input in satoshi mode parses to the right Money", (tester) async {
      final changes = <Money?>[];
      await _pump(
        tester,
        MoneyTextField(
          currency: CryptoCurrency.btc,
          initialAmount: _btcHalf,
          onChanged: changes.add,
        ),
        _satoshiMode,
      );

      await tester.enterText(find.byType(TextField), "25000000");
      await tester.pump();

      expect(changes.last, Money.fromInt(25000000, CryptoCurrency.btc));
      expect(find.text("25000000"), findsOneWidget);
    });

    testWidgets("empty input reports null", (tester) async {
      final changes = <Money?>[];
      await _pump(
        tester,
        MoneyTextField(
          currency: CryptoCurrency.btc,
          initialAmount: _btcHalf,
          onChanged: changes.add,
        ),
        _bitcoinMode,
      );

      await tester.enterText(find.byType(TextField), "");
      await tester.pump();

      expect(changes.last, isNull);
    });

    testWidgets("invalid input reports null", (tester) async {
      final changes = <Money?>[];
      await _pump(
        tester,
        MoneyTextField(
          currency: CryptoCurrency.btc,
          initialAmount: _btcHalf,
          onChanged: changes.add,
        ),
        _bitcoinMode,
      );

      await tester.enterText(find.byType(TextField), ".");
      await tester.pump();

      expect(changes.last, isNull);
    });

    testWidgets("a comma is normalized to a decimal point", (tester) async {
      final changes = <Money?>[];
      await _pump(
        tester,
        MoneyTextField(
          currency: CryptoCurrency.btc,
          initialAmount: _btcHalf,
          onChanged: changes.add,
        ),
        _bitcoinMode,
      );

      await tester.enterText(find.byType(TextField), "0,25");
      await tester.pump();

      expect(find.text("0.25"), findsOneWidget);
      expect(changes.last, Money.fromInt(25000000, CryptoCurrency.btc));
    });

    testWidgets("satoshi mode rejects fractional input", (tester) async {
      final cubit = _cubit(_satoshiMode);
      final controller = MoneyEditingController(currency: CryptoCurrency.btc, settings: cubit);
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _satoshiMode,
        cubit: cubit,
      );

      await tester.enterText(find.byType(TextField), "1.5");
      await tester.pump();

      expect(controller.text, isEmpty);
      expect(controller.amount, isNull);
      expect(find.text("1.5"), findsNothing);
    });
  });

  group("settings changes", () {
    testWidgets("switching to sats re-renders the same amount in base units", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final controller = MoneyEditingController(
        currency: CryptoCurrency.btc,
        settings: cubit,
        amount: _btcHalf,
      );
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _bitcoinMode,
        cubit: cubit,
      );

      expect(find.text("0.5"), findsOneWidget);

      cubit.setState(_satoshiMode);
      await tester.pump();

      expect(find.text("50000000"), findsOneWidget);
      expect(controller.amount, _btcHalf);
    });

    testWidgets("switching back to bitcoin renders the decimal amount again", (tester) async {
      final cubit = await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, initialAmount: _btcFull),
        _satoshiMode,
      );

      expect(find.text("12345678"), findsOneWidget);

      cubit.setState(_bitcoinMode);
      await tester.pump();

      expect(find.text("0.12345678"), findsOneWidget);
    });

    testWidgets("changing only the balance display mode leaves editing untouched", (tester) async {
      final cubit = await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, initialAmount: _btcHalf),
        _bitcoinMode,
      );

      cubit.setState(_hiddenBitcoinMode);
      await tester.pump();

      expect(find.text("0.5"), findsOneWidget);
      expect(find.text("●●●●●●"), findsNothing);
    });
  });

  group("MoneyEditingController", () {
    testWidgets("an external controller drives the field", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final controller = MoneyEditingController(
        currency: CryptoCurrency.btc,
        settings: cubit,
        amount: _btcHalf,
      );
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _bitcoinMode,
        cubit: cubit,
      );

      expect(find.text("0.5"), findsOneWidget);

      controller.amount = Money.fromInt(125000000, CryptoCurrency.btc);
      await tester.pump();

      expect(find.text("1.25"), findsOneWidget);
    });

    testWidgets("typing updates controller.amount", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final controller = MoneyEditingController(currency: CryptoCurrency.btc, settings: cubit);
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _bitcoinMode,
        cubit: cubit,
      );

      await tester.enterText(find.byType(TextField), "1.25");
      await tester.pump();

      expect(controller.amount, Money.fromInt(125000000, CryptoCurrency.btc));
    });

    testWidgets("controller.amount matches the base-unit input", (tester) async {
      final cubit = _cubit(_satoshiMode);
      final controller = MoneyEditingController(currency: CryptoCurrency.btc, settings: cubit);
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _satoshiMode,
        cubit: cubit,
      );

      await tester.enterText(find.byType(TextField), "25000");
      await tester.pump();

      expect(controller.amount, Money.fromInt(25000, CryptoCurrency.btc));
    });

    testWidgets("an external controller is not disposed with the widget", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final controller = MoneyEditingController(
        currency: CryptoCurrency.btc,
        settings: cubit,
        amount: _btcHalf,
      );
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _bitcoinMode,
        cubit: cubit,
      );

      await tester.pumpWidget(const SizedBox.shrink());

      // Would throw if the widget disposed the external controller.
      controller.text = "1";
      expect(controller.text, "1");
    });

    testWidgets("text set before attach is parsed in the current unit", (tester) async {
      final cubit = _cubit(_satoshiMode);
      final controller = MoneyEditingController(currency: CryptoCurrency.btc, settings: cubit);
      addTearDown(controller.dispose);

      controller.text = "50000000";

      expect(controller.amount, Money.fromInt(50000000, CryptoCurrency.btc));

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _satoshiMode,
        cubit: cubit,
      );

      expect(find.text("50000000"), findsOneWidget);
      expect(controller.amount, Money.fromInt(50000000, CryptoCurrency.btc));
    });

    testWidgets("unit changes while unmounted preserve the amount", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final controller = MoneyEditingController(
        currency: CryptoCurrency.btc,
        settings: cubit,
        amount: _btcHalf,
      );
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _bitcoinMode,
        cubit: cubit,
      );
      expect(find.text("0.5"), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      cubit.setState(_satoshiMode);
      await tester.pump();

      expect(controller.text, "50000000");
      expect(controller.amount, _btcHalf);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _satoshiMode,
        cubit: cubit,
      );

      expect(find.text("50000000"), findsOneWidget);
      expect(controller.amount, _btcHalf);
    });

    testWidgets("text set while unmounted uses the current unit", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final controller = MoneyEditingController(currency: CryptoCurrency.btc, settings: cubit);
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _bitcoinMode,
        cubit: cubit,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      cubit.setState(_satoshiMode);

      controller.text = "25000000";

      expect(controller.amount, Money.fromInt(25000000, CryptoCurrency.btc));

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _satoshiMode,
        cubit: cubit,
      );

      expect(find.text("25000000"), findsOneWidget);
      expect(controller.amount, Money.fromInt(25000000, CryptoCurrency.btc));
    });
  });

  group("widget updates", () {
    testWidgets("swapping the external controller shows the new amount", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final first = MoneyEditingController(
        currency: CryptoCurrency.btc,
        settings: cubit,
        amount: _btcHalf,
      );
      final second = MoneyEditingController(
        currency: CryptoCurrency.btc,
        settings: cubit,
        amount: _btcFull,
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: first),
        _bitcoinMode,
        cubit: cubit,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<MoneySettingsCubit>.value(
            value: cubit,
            child: Scaffold(
              body: Center(
                child: MoneyTextField(currency: CryptoCurrency.btc, controller: second),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text("0.12345678"), findsOneWidget);
    });

    testWidgets("changing the currency of an owned controller reports the reset", (tester) async {
      final changes = <Money?>[];
      final cubit = await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, onChanged: changes.add),
        _bitcoinMode,
      );

      await tester.enterText(find.byType(TextField), "0.3");
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<MoneySettingsCubit>.value(
            value: cubit,
            child: Scaffold(
              body: Center(
                child: MoneyTextField(currency: CryptoCurrency.xmr, onChanged: changes.add),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(changes.last, isNull);
      expect(_textField(tester).controller!.text, isEmpty);
    });

    testWidgets("a controller switch before the reset callback does not report the replacement", (
      tester,
    ) async {
      final changes = <Money?>[];
      final cubit = _cubit(_bitcoinMode);
      final replacement = MoneyEditingController(
        currency: CryptoCurrency.xmr,
        settings: cubit,
        amount: _xmrHalf,
      );
      addTearDown(replacement.dispose);

      await _pump(
        tester,
        MoneyTextField(
          currency: CryptoCurrency.btc,
          initialAmount: _btcHalf,
          onChanged: changes.add,
        ),
        _bitcoinMode,
        cubit: cubit,
      );

      final element = tester.element(find.byType(MoneyTextField));

      // Apply two updates before a frame runs: the first triggers the owned
      // controller reset notification, the second swaps in another controller.
      final root = tester.binding.rootElement!;
      root.owner!.buildScope(root, () {
        element.update(MoneyTextField(currency: CryptoCurrency.xmr, onChanged: changes.add));
        element.update(
          MoneyTextField(
            currency: CryptoCurrency.xmr,
            controller: replacement,
            onChanged: changes.add,
          ),
        );
      });

      await tester.pump();

      expect(changes, isEmpty);
      expect(find.text("0.5"), findsOneWidget);
    });
  });

  group("unit switching edge cases", () {
    testWidgets("a lone decimal point is cleared when switching to sats", (tester) async {
      final cubit = _cubit(_bitcoinMode);
      final controller = MoneyEditingController(currency: CryptoCurrency.btc, settings: cubit);
      addTearDown(controller.dispose);

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, controller: controller),
        _bitcoinMode,
        cubit: cubit,
      );

      await tester.enterText(find.byType(TextField), ".");
      await tester.pump();

      cubit.setState(_satoshiMode);
      await tester.pump();

      expect(controller.text, isEmpty);

      await tester.enterText(find.byType(TextField), "5");
      await tester.pump();

      expect(controller.amount, Money.fromInt(5, CryptoCurrency.btc));
    });

    testWidgets("sats mode shows a keyboard without a decimal key", (tester) async {
      await _pump(tester, const MoneyTextField(currency: CryptoCurrency.btc), _satoshiMode);

      expect(_textField(tester).keyboardType.decimal, isFalse);
    });
  });

  group("text field options", () {
    testWidgets("no currency symbol is rendered", (tester) async {
      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, initialAmount: _btcHalf),
        _bitcoinMode,
      );

      expect(_textField(tester).decoration?.suffixText, isNull);
      expect(find.text("BTC"), findsNothing);
    });

    testWidgets("amount input is single line without suggestions", (tester) async {
      await _pump(tester, const MoneyTextField(currency: CryptoCurrency.btc), _bitcoinMode);

      final textField = _textField(tester);
      expect(textField.maxLines, 1);
      expect(textField.autocorrect, isFalse);
      expect(textField.enableSuggestions, isFalse);
    });

    testWidgets("onTap and onTapOutside are forwarded", (tester) async {
      void onTap() {}
      void onTapOutside(PointerDownEvent _) {}

      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, onTap: onTap, onTapOutside: onTapOutside),
        _bitcoinMode,
      );

      final textField = _textField(tester);
      expect(textField.onTap, same(onTap));
      expect(textField.onTapOutside, same(onTapOutside));
    });

    testWidgets("decoration.errorText is shown", (tester) async {
      await _pump(
        tester,
        const MoneyTextField(
          currency: CryptoCurrency.btc,
          decoration: InputDecoration(errorText: "Too much"),
        ),
        _bitcoinMode,
      );

      expect(find.text("Too much"), findsOneWidget);
    });

    testWidgets("onSubmitted fires on submit", (tester) async {
      String? submitted;
      await _pump(
        tester,
        MoneyTextField(currency: CryptoCurrency.btc, onSubmitted: (text) => submitted = text),
        _bitcoinMode,
      );

      await tester.enterText(find.byType(TextField), "1.5");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(submitted, "1.5");
    });
  });
}
