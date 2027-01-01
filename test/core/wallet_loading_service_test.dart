import "dart:async";

import "package:another_flushbar/flushbar.dart";
import "package:cake_wallet/core/key_service.dart";
import "package:cake_wallet/core/wallet_loading_service.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockKeyService extends Mock implements KeyService {}

class _MockSharedPreferences extends Mock implements SharedPreferences {}

void main() {
  testWidgets("OK closes the corrupted seeds popup while the copy toast is showing", (
    tester,
  ) async {
    var clipboard = "";
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == "Clipboard.setData") {
        clipboard = (call.arguments as Map)["text"] as String;
      }
      return call.method == "Clipboard.getData" ? {"text": clipboard} : null;
    });
    final service = WalletLoadingService(
      _MockSharedPreferences(),
      _MockKeyService(),
      (_) => throw UnimplementedError(),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale("en"),
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: const Scaffold(body: Text("home")),
      ),
    );
    final context = tester.element(find.text("home"));
    unawaited(showDialog<void>(context: context, builder: (_) => const Text("notice")));
    await tester.pumpAndSettle();
    unawaited(service.showSeedsPopup(context, "corrupted wallet seeds"));
    await tester.pumpAndSettle();

    await tester.tap(find.text("Copy"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Flushbar<void>), findsOneWidget);
    expect(clipboard, "corrupted wallet seeds");

    await tester.tap(find.text("OK"));
    await tester.pumpAndSettle();
    expect(find.text("corrupted wallet seeds"), findsNothing);
    expect(find.text("home"), findsOneWidget);

    await tester.pump(const Duration(seconds: 60));
    expect(clipboard, isEmpty);
  });
}
