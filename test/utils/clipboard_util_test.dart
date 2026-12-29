import "dart:async";
import "dart:ui";

import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/utils/clipboard_util.dart";
import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";

const _secret = "example recovery phrase";
const _nativeUtils = MethodChannel("com.cake_wallet/native_utils");
final _busy = PlatformException(code: "Clipboard error", message: "Unable to open clipboard");

class _FakeClipboard {
  String text = "";
  bool isConcealed = false;
  bool wasRead = false;
  bool acceptsWrites = true;
  bool isOpenInAnotherApp = false;
  bool isMinimizedOrHidden = true;
  Completer<void>? pendingRead;

  void copyInAnotherApp(String value) {
    text = value;
    isConcealed = false;
  }

  Future<Object?> handlePlatformCall(MethodCall call) async {
    if (isOpenInAnotherApp && call.method.startsWith("Clipboard.")) {
      throw _busy;
    }

    switch (call.method) {
      case "Clipboard.setData":
        if (acceptsWrites) {
          text = (call.arguments as Map)["text"] as String;
        }
        return null;
      case "Clipboard.getData":
        wasRead = true;
        final current = text;
        await pendingRead?.future;
        return {"text": current};
      default:
        return null;
    }
  }

  Future<Object?> handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case "copyConcealed":
        text = call.arguments as String;
        isConcealed = true;
        return null;
      case "clearConcealed":
        if (isConcealed) {
          text = "";
        }
        return null;
      default:
        return isMinimizedOrHidden;
    }
  }
}

void main() {
  late _FakeClipboard clipboard;

  Future<void> pumpApp(WidgetTester tester) async {
    clipboard = _FakeClipboard();
    tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, clipboard.handlePlatformCall)
      ..setMockMethodCallHandler(_nativeUtils, clipboard.handleNativeCall);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale("en"),
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: Builder(
          builder: (context) => Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (final (label, text, isSensitive) in const [
                ("copy secret", _secret, true),
                ("copy another secret", "another recovery phrase", true),
                ("copy address", "address", false),
              ])
                TextButton(
                  onPressed: () =>
                      ClipboardUtil.copyToClipboard(context, text, isSensitive: isSensitive),
                  child: Text(label),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> moveTo(WidgetTester tester, List<AppLifecycleState> states) async {
    states.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump();
  }

  Future<void> hide(WidgetTester tester) =>
      moveTo(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);

  Future<void> show(WidgetTester tester) =>
      moveTo(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);

  testWidgets("clears a sensitive copy after 60 seconds and says so", (tester) async {
    await pumpApp(tester);
    await tap(tester, "copy secret");
    expect(find.text("Copied to Clipboard\nIt will be cleared in 60 seconds"), findsOneWidget);

    await tester.pump(const Duration(seconds: 59));
    expect(clipboard.text, _secret);
    expect(clipboard.isConcealed, defaultTargetPlatform == TargetPlatform.macOS);

    await tester.pump(const Duration(seconds: 1));
    expect(clipboard.text, isEmpty);
    expect(clipboard.wasRead, defaultTargetPlatform != TargetPlatform.macOS);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets("leaves an ordinary copy alone", (tester) async {
    await pumpApp(tester);
    await tap(tester, "copy address");
    expect(find.text("Copied to Clipboard"), findsOneWidget);

    await tester.pump(const Duration(minutes: 5));
    await hide(tester);
    await show(tester);
    expect(clipboard.text, "address");
  }, variant: TargetPlatformVariant.desktop());

  testWidgets("keeps what was copied after the sensitive text", (tester) async {
    await pumpApp(tester);
    await tap(tester, "copy secret");
    clipboard.copyInAnotherApp("something else");

    await tester.pump(const Duration(seconds: 60));
    expect(clipboard.text, "something else");
  }, variant: TargetPlatformVariant.desktop());

  testWidgets(
    "keeps the same text when another app copies it after the clear",
    (tester) async {
      await pumpApp(tester);
      await tap(tester, "copy secret");
      await moveTo(tester, [AppLifecycleState.inactive]);
      await tester.pump(const Duration(seconds: 60));
      expect(clipboard.text, isEmpty);

      clipboard.copyInAnotherApp(_secret);
      await moveTo(tester, [AppLifecycleState.resumed]);
      expect(clipboard.text, _secret);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS, TargetPlatform.windows}),
  );

  testWidgets("gives a newer sensitive copy its own 60 seconds", (tester) async {
    await pumpApp(tester);
    await tap(tester, "copy secret");
    await tester.pump(const Duration(seconds: 40));
    await tap(tester, "copy another secret");

    await tester.pump(const Duration(seconds: 40));
    expect(clipboard.text, "another recovery phrase");

    await tester.pump(const Duration(seconds: 20));
    expect(clipboard.text, isEmpty);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets(
    "gives a sensitive copy made during a clear its own 60 seconds",
    (tester) async {
      await pumpApp(tester);
      await tap(tester, "copy secret");
      clipboard.pendingRead = Completer<void>();
      await tester.pump(const Duration(seconds: 60));
      await tap(tester, "copy another secret");
      clipboard.pendingRead!.complete();
      await tester.pump(const Duration(seconds: 59));
      expect(clipboard.text, "another recovery phrase");

      await tester.pump(const Duration(seconds: 1));
      expect(clipboard.text, isEmpty);
    },
    variant: TargetPlatformVariant.desktop(),
  );

  testWidgets("clears when the app is minimised or hidden", (tester) async {
    await pumpApp(tester);
    await tap(tester, "copy secret");
    await hide(tester);
    expect(clipboard.text, isEmpty);

    await show(tester);
    await tester.pump(const Duration(seconds: 3));
  }, variant: TargetPlatformVariant.desktop());

  testWidgets(
    "keeps the copy while another window covers the app on macOS",
    (tester) async {
      await pumpApp(tester);
      clipboard.isMinimizedOrHidden = false;
      await tap(tester, "copy secret");
      await hide(tester);
      await show(tester);
      expect(clipboard.text, _secret);

      await tester.pump(const Duration(seconds: 60));
      expect(clipboard.text, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    "clears again on focus when the first try had no effect",
    (tester) async {
      await pumpApp(tester);
      await tap(tester, "copy secret");
      await moveTo(tester, [AppLifecycleState.inactive]);
      clipboard.acceptsWrites = false;
      await tester.pump(const Duration(seconds: 60));
      expect(clipboard.text, _secret);

      clipboard.acceptsWrites = true;
      await moveTo(tester, [AppLifecycleState.resumed]);
      expect(clipboard.text, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    "tries again when another app has the clipboard open",
    (tester) async {
      await pumpApp(tester);
      await tap(tester, "copy secret");
      clipboard.isOpenInAnotherApp = true;
      await tester.pump(const Duration(seconds: 60));
      expect(clipboard.text, _secret);

      clipboard.isOpenInAnotherApp = false;
      await tester.pump(const Duration(seconds: 5));
      expect(clipboard.text, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    "gives a sensitive copy made after failed clears its own 60 seconds",
    (tester) async {
      await pumpApp(tester);
      await tap(tester, "copy secret");
      clipboard.isOpenInAnotherApp = true;
      await Future.wait([ClipboardUtil.clearSensitiveData(), ClipboardUtil.clearSensitiveData()]);

      clipboard.isOpenInAnotherApp = false;
      await tap(tester, "copy another secret");
      await tester.pump(const Duration(seconds: 59));
      expect(clipboard.text, "another recovery phrase");

      await tester.pump(const Duration(seconds: 1));
      expect(clipboard.text, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    "gives a sensitive copy made while a clear fails its own 60 seconds",
    (tester) async {
      await pumpApp(tester);
      await tap(tester, "copy secret");
      clipboard.pendingRead = Completer<void>();
      await tester.pump(const Duration(seconds: 60));
      await tap(tester, "copy another secret");
      clipboard.pendingRead!.completeError(_busy);
      clipboard.pendingRead = null;
      await tester.pump(const Duration(seconds: 59));
      expect(clipboard.text, "another recovery phrase");

      await tester.pump(const Duration(seconds: 1));
      expect(clipboard.text, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets("clears before the app quits", (tester) async {
    await pumpApp(tester);
    await tap(tester, "copy secret");

    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(clipboard.text, isEmpty);
    await tester.pump(const Duration(seconds: 3));
  }, variant: TargetPlatformVariant.desktop());

  testWidgets("quits even when the clipboard doesn't respond", (tester) async {
    await pumpApp(tester);
    await tap(tester, "copy secret");
    clipboard.pendingRead = Completer<void>();

    AppExitResponse? response;
    unawaited(tester.binding.handleRequestAppExit().then((value) => response = value));
    await tester.pump(const Duration(seconds: 1));
    expect(response, AppExitResponse.exit);
    await tester.pump(const Duration(seconds: 3));
  }, variant: TargetPlatformVariant.desktop());
}
