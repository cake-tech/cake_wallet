import 'package:cake_wallet/core/screen_privacy.dart';
import 'package:cake_wallet/core/screen_privacy_placeholder.dart';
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
      expect(controller.sensitiveRoute.value, Routes.showKeys);

      observer.didPop(keys, home);
      expect(controller.sensitive.value, isFalse);
      expect(controller.sensitiveRoute.value, isNull);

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
      expect(controller.sensitiveRoute.value, Routes.backup);

      observer.didReplace(newRoute: dashboard, oldRoute: backup);
      expect(controller.sensitive.value, isFalse);
      expect(controller.sensitiveRoute.value, isNull);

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
      expect(controller.sensitiveRoute.value, Routes.showKeys);

      modalObserver.didPop(keys, disclaimer);
      expect(controller.sensitive.value, isFalse);
      expect(controller.sensitiveRoute.value, isNull);

      modalObserver.didPush(keys, disclaimer);
      modalObserver.dispose();
      expect(controller.sensitive.value, isFalse);
    });
  });

  group('ScreenPrivacyOverlay', () {
    testWidgets('shows an opaque themed placeholder when the app leaves the foreground', (
      tester,
    ) async {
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

      expect(find.byKey(privacyCoverKey), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byKey(privacyCoverKey), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      final cover = tester.widget<ColoredBox>(find.byKey(privacyCoverKey));
      expect(cover.color.a, 1.0);

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(
        find.descendant(of: find.byKey(privacyCoverKey), matching: find.byType(Image)),
        findsOneWidget,
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byKey(privacyCoverKey), findsNothing);
    });

    testWidgets('does not cover a non-sensitive screen when the app leaves the foreground', (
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
      expect(find.byKey(privacyCoverKey), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('ScreenPrivacyPlaceholder', () {
    test('maps sensitive routes to distinct page styles', () {
      expect(screenPrivacyPageStyle(Routes.seed), ScreenPrivacyPageStyle.seed);
      expect(
        screenPrivacyPageStyle(Routes.walletSeedVerificationPage),
        ScreenPrivacyPageStyle.seed,
      );
      expect(screenPrivacyPageStyle(Routes.showKeys), ScreenPrivacyPageStyle.keys);
      expect(screenPrivacyPageStyle(Routes.fullscreenQR), ScreenPrivacyPageStyle.qr);
      expect(screenPrivacyPageStyle(Routes.setup_2faQRPage), ScreenPrivacyPageStyle.twoFactorQr);
      expect(screenPrivacyPageStyle(Routes.backup), ScreenPrivacyPageStyle.backup);
      expect(screenPrivacyPageStyle(Routes.editBackupPassword), ScreenPrivacyPageStyle.password);
      expect(screenPrivacyPageStyle(Routes.restoreWallet), ScreenPrivacyPageStyle.restore);
      expect(
        screenPrivacyPageStyle(Routes.restoreWalletFromSeedKeys),
        ScreenPrivacyPageStyle.restore,
      );
      expect(screenPrivacyPageStyle(Routes.securityBackupPage), ScreenPrivacyPageStyle.security);
      expect(
        screenPrivacyPageStyle(Routes.securityBackupDuressPin),
        ScreenPrivacyPageStyle.security,
      );
    });

    testWidgets('renders a blurred placeholder PNG for a sensitive route', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (builderContext) {
              context = builderContext;
              return const SizedBox();
            },
          ),
        ),
      );

      await tester.runAsync(() async {
        final png = await renderScreenPrivacyPlaceholderPng(
          context: context,
          routeName: Routes.seed,
        );
        expect(png, isNotNull);
        expect(png!.length, greaterThan(100));
        expect(png.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
      });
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
