import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/src/screens/pin_code/pin_code_widget.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  testWidgets("a window shortened after opening keeps every key 48 pt wide inside the keypad", (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);

    final pinCodeKey = GlobalKey<PinCodeState>();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: PinCodeWidget(
          key: pinCodeKey,
          onFullPin: (_, _) {},
          onChangedPin: (_) {},
          initialPinLength: 4,
          hasLengthSwitcher: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(800, 300);
    await tester.pumpAndSettle();

    final deleteKey = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.identifier == "pin_code_delete_button_key",
    );
    final keys = [
      for (var digit = 0; digit <= 9; digit++) find.byKey(ValueKey("pin_code_button_${digit}_key")),
      deleteKey,
    ];
    final keypad = tester.getRect(find.byType(GridView));
    for (final key in keys) {
      final rect = tester.getRect(key);
      expect(rect.width, greaterThanOrEqualTo(kMinInteractiveDimension));
      expect(rect.top, greaterThanOrEqualTo(keypad.top));
      expect(rect.bottom, lessThanOrEqualTo(keypad.bottom + 0.01));
    }

    await tester.tap(find.byKey(const ValueKey("pin_code_button_0_key")));
    await tester.pump();
    expect(pinCodeKey.currentState!.pin, "0");

    await tester.tap(deleteKey);
    await tester.pump();
    expect(pinCodeKey.currentState!.pin, isEmpty);
  });
}
