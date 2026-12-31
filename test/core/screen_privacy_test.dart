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
  late ScreenPrivacyRouteObserver observer;
  late List<MethodCall> calls;

  setUp(() {
    controller = ScreenPrivacyController();
    observer = ScreenPrivacyRouteObserver(controller: controller);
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

      observer.didPush(home, null);
      expect(controller.sensitive.value, isFalse);

      observer.didPush(keys, home);
      expect(controller.sensitive.value, isTrue);

      observer.didPop(keys, home);
      expect(controller.sensitive.value, isFalse);

      await Future<void>.delayed(Duration.zero);

      expect(calls.map((call) => call.method), everyElement('setSensitiveScreen'));
      expect(calls.map((call) => call.arguments), <Object?>[
        <String, bool>{'isSensitiveScreen': true},
        <String, bool>{'isSensitiveScreen': false},
      ]);
    });

    test('keeps protection across replacements between sensitive routes', () async {
      final dashboard = _route(Routes.dashboard);
      final keys = _route(Routes.showKeys);
      final backup = _route(Routes.backup);

      observer.didPush(dashboard, null);
      observer.didPush(keys, dashboard);
      observer.didReplace(newRoute: backup, oldRoute: keys);
      expect(controller.sensitive.value, isTrue);

      observer.didReplace(newRoute: dashboard, oldRoute: backup);
      expect(controller.sensitive.value, isFalse);

      await Future<void>.delayed(Duration.zero);

      expect(calls, hasLength(2));
    });

    test('clears protection when a sensitive screen is removed', () async {
      final dashboard = _route(Routes.dashboard);
      final keys = _route(Routes.showKeys);

      observer.didPush(dashboard, null);
      observer.didPush(keys, dashboard);
      observer.didRemove(keys, dashboard);

      expect(controller.sensitive.value, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(2));
    });

    test('keeps protection across a root and a nested navigator', () async {
      final modalObserver = ScreenPrivacyRouteObserver(controller: controller);
      final dashboard = _route(Routes.dashboard);
      final disclaimer = _route(Routes.showKeysDisclaimer);
      final keys = _route(Routes.showKeys);

      observer.didPush(dashboard, null);
      modalObserver.didPush(disclaimer, null);
      expect(controller.sensitive.value, isFalse);

      modalObserver.didPush(keys, disclaimer);
      expect(controller.sensitive.value, isTrue);

      modalObserver.didPop(keys, disclaimer);
      expect(controller.sensitive.value, isFalse);

      modalObserver.didPush(keys, disclaimer);
      modalObserver.dispose();
      expect(controller.sensitive.value, isFalse);
    });
  });

  group('ScreenPrivacyOverlay', () {
    testWidgets('blurs a sensitive screen when the app leaves the foreground', (tester) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      final dashboard = _route(Routes.dashboard);
      final keys = _route(Routes.showKeys);
      observer.didPush(dashboard, null);
      observer.didPush(keys, dashboard);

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
      observer.didPush(_route(Routes.dashboard), null);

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

  group('ScreenPrivacyRouteObserver', () {
    testWidgets('tracks routes pushed in a nested navigator', (tester) async {
      final modalObserver = ScreenPrivacyRouteObserver(controller: controller);
      addTearDown(modalObserver.dispose);
      late BuildContext modalContext;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Navigator(
                        observers: <NavigatorObserver>[modalObserver],
                        onGenerateRoute: (settings) => MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => Builder(
                            builder: (context) {
                              modalContext = context;
                              return const SizedBox();
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(controller.sensitive.value, isFalse);

      Navigator.of(modalContext).pushNamed(Routes.showKeys);
      await tester.pumpAndSettle();
      expect(controller.sensitive.value, isTrue);

      Navigator.of(modalContext).pop();
      await tester.pumpAndSettle();
      expect(controller.sensitive.value, isFalse);
    });
  });
}
