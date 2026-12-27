import "dart:async";

import "package:cake_wallet/core/auth_service.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/biometric_auth.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/router.dart" as app_router;
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/auth/auth_page.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/auth_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockAuthService extends Mock implements AuthService {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockSharedPreferences extends Mock implements SharedPreferences {}

class _MockBiometricAuth extends Mock implements BiometricAuth {}

void main() {
  late _MockAuthService authService;
  late _MockSharedPreferences preferences;
  late int createdViewModels;

  setUp(() {
    S.current = const S();
    authService = _MockAuthService();
    preferences = _MockSharedPreferences();
    when(() => preferences.setInt(any(), any())).thenAnswer((_) async => true);
    createdViewModels = 0;
    final settingsStore = _MockSettingsStore();
    when(() => settingsStore.pinCodeLength).thenReturn(4);
    when(() => settingsStore.allowBiometricalAuthentication).thenReturn(false);

    // same registration as di.dart: every AuthPage gets a new view model
    getIt.registerFactoryParam<AuthPage, OnAuthenticationFinished, bool>(
      (onAuthenticationFinished, closable) {
        createdViewModels++;
        return AuthPage(
          AuthViewModel(
            authService,
            preferences,
            settingsStore,
            _MockBiometricAuth(),
          ),
          onAuthenticationFinished: onAuthenticationFinished,
          closable: closable,
        );
      },
    );
  });

  tearDown(getIt.reset);

  // Rebuilding the Navigator rebuilds its routes' pages, as the swap modal does.
  Future<({List<bool> results, void Function() rebuild})> openPrompt(WidgetTester tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final results = <bool>[];
    late StateSetter setOuterState;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.delegate.supportedLocales,
        home: StatefulBuilder(
          builder: (_, setState) {
            setOuterState = setState;
            return Navigator(
              key: navigatorKey,
              onGenerateRoute: (settings) => settings.name == "/"
                  ? MaterialPageRoute<void>(builder: (_) => const SizedBox())
                  : app_router.createRoute(settings),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    void onFinished(bool isAuthenticated, AuthPageState page) {
      if (isAuthenticated) {
        unawaited(page.close().then((_) => results.add(true)));
      } else {
        results.add(false);
      }
    }

    unawaited(navigatorKey.currentState!.pushNamed(Routes.auth, arguments: onFinished));
    await tester.pumpAndSettle();
    expect(find.byType(AuthPage), findsOneWidget);

    return (results: results, rebuild: () => setOuterState(() {}));
  }

  Future<void> enterPin(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text("1"));
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets("closes after a correct PIN", (tester) async {
    when(() => authService.authenticate(any())).thenAnswer((_) async => true);
    final prompt = await openPrompt(tester);

    await enterPin(tester);

    expect(find.byType(AuthPage), findsNothing);
    expect(prompt.results, [true]);
  });

  testWidgets("closes after a correct PIN when the route was rebuilt first", (tester) async {
    when(() => authService.authenticate(any())).thenAnswer((_) async => true);
    final prompt = await openPrompt(tester);

    prompt.rebuild();
    await tester.pumpAndSettle();
    expect(createdViewModels, greaterThan(1));
    await enterPin(tester);

    expect(find.byType(AuthPage), findsNothing);
    expect(prompt.results, [true]);
  });

  testWidgets("still reports a wrong PIN when the route was rebuilt first", (tester) async {
    when(() => authService.authenticate(any())).thenAnswer((_) async => false);
    final prompt = await openPrompt(tester);

    prompt.rebuild();
    await tester.pumpAndSettle();
    await enterPin(tester);

    expect(find.byType(AuthPage), findsOneWidget);
    expect(prompt.results, [false]);
  });

  testWidgets("locks after three wrong PINs even if the route was rebuilt between them",
      (tester) async {
    when(() => authService.authenticate(any())).thenAnswer((_) async => false);
    final prompt = await openPrompt(tester);

    for (var i = 0; i < AuthViewModelBase.maxFailedLogins; i++) {
      verifyNever(() => preferences.setInt(any(), any()));
      await enterPin(tester);
      prompt.rebuild();
      await tester.pumpAndSettle();
    }

    expect(prompt.results, [false, false, false]);
    verify(() => preferences.setInt(any(), any())).called(1);
  });
}
