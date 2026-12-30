import 'package:cake_wallet/core/screen_privacy.dart';
import 'package:cake_wallet/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('com.cake_wallet/native_utils');

MaterialPageRoute<void> _route(String name) => MaterialPageRoute<void>(
  builder: (_) => const SizedBox(),
  settings: RouteSettings(name: name),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ScreenPrivacyController controller;
  late List<MethodCall> calls;

  setUp(() {
    controller = ScreenPrivacyController();
    calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (MethodCall call) async {
        calls.add(call);
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      null,
    );
  });

  group('ScreenPrivacyController', () {
    test('enables protection only while a sensitive route is on top', () async {
      final home = _route(Routes.dashboard);
      final keys = _route(Routes.showKeys);

      controller.onRoutePush(home);
      expect(controller.sensitive.value, isFalse);

      controller.onRoutePush(keys);
      expect(controller.sensitive.value, isTrue);

      controller.onRoutePop(keys);
      expect(controller.sensitive.value, isFalse);

      await Future<void>.delayed(Duration.zero);

      expect(calls.map((call) => call.method), everyElement('setSensitiveScreen'));
      expect(calls.map((call) => call.arguments), <Object?>[
        <String, bool>{'isSensitiveScreen': true},
        <String, bool>{'isSensitiveScreen': false},
      ]);
    });

    test('keeps protection across replacements between sensitive routes', () async {
      final keys = _route(Routes.showKeys);
      final backup = _route(Routes.backup);
      final dashboard = _route(Routes.dashboard);

      controller.onRoutePush(_route(Routes.dashboard));
      controller.onRoutePush(keys);
      controller.onRouteReplace(keys, backup);
      expect(controller.sensitive.value, isTrue);

      controller.onRouteReplace(backup, dashboard);
      expect(controller.sensitive.value, isFalse);

      await Future<void>.delayed(Duration.zero);

      expect(calls, hasLength(2));
    });

    test('clears protection when a sensitive screen is removed', () async {
      final keys = _route(Routes.showKeys);

      controller.onRoutePush(_route(Routes.dashboard));
      controller.onRoutePush(keys);
      controller.onRouteRemove(keys);

      expect(controller.sensitive.value, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(2));
    });
  });

  group('ScreenPrivacyOverlay', () {
    testWidgets('blurs a sensitive screen when the app leaves the foreground', (tester) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      controller.onRoutePush(_route(Routes.dashboard));
      controller.onRoutePush(_route(Routes.showKeys));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => ScreenPrivacyOverlay(controller: controller, child: child!),
          home: const Scaffold(body: Text('secret')),
        ),
      );
      await tester.pump();

      expect(find.byType(BackdropFilter), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byType(BackdropFilter), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('does not blur a non-sensitive screen when the app leaves the foreground', (
      tester,
    ) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      controller.onRoutePush(_route(Routes.dashboard));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => ScreenPrivacyOverlay(controller: controller, child: child!),
          home: const Scaffold(body: Text('public')),
        ),
      );
      await tester.pump();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });
}
