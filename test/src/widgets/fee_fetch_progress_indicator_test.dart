import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/fee_fetch_progress_indicator.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  Future<double?> ringValue(WidgetTester tester, int resolved, int total) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale("en"),
        supportedLocales: S.delegate.supportedLocales,
        localizationsDelegates: const [
          S.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        home: Scaffold(
          body: FeeFetchProgressIndicator(resolved: resolved, total: total),
        ),
      ),
    );
    await tester.pump();
    return tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value;
  }

  testWidgets("spins until the first input is resolved, then fills up", (tester) async {
    expect(await ringValue(tester, 0, 0), isNull);
    expect(find.byType(Text), findsNothing);

    expect(await ringValue(tester, 0, 365), isNull);
    expect(find.text("0/365"), findsOneWidget);

    expect(await ringValue(tester, 73, 365), 0.2);
    expect(find.text("73/365"), findsOneWidget);
  });
}
