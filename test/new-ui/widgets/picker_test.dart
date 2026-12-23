import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/picker.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/themes/theme_classes/light_theme.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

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

  testWidgets("labels the custom value page's button in the app's language", (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale("ar"),
        theme: LightTheme().themeData,
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: Material(
          child: PickerSliderPage<int>(
            title: "",
            sliderInitialValue: 1,
            sliderMaxValue: 10,
            onSubmitted: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final arabic = S.of(tester.element(find.byType(PickerSliderPage<int>)));
    expect(arabic.continue_text, isNot("Continue"));
    expect(find.widgetWithText(NewPrimaryButton, arabic.continue_text), findsOneWidget);
  });
}
