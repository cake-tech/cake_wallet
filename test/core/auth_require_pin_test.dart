import "dart:async";

import "package:cake_wallet/core/auth_service.dart";
import "package:cake_wallet/core/execution_state.dart";
import "package:cake_wallet/core/reset_service.dart";
import "package:cake_wallet/core/secure_storage.dart";
import "package:cake_wallet/entities/biometric_auth.dart";
import "package:cake_wallet/entities/pin_code_required_duration.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/authentication_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/auth_view_model.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockSecureStorage extends Mock implements SecureStorage {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockAppStore extends Mock implements AppStore {}

class _MockResetService extends Mock implements ResetService {}

class _MockAuthService extends Mock implements AuthService {}

class _MockBiometricAuth extends Mock implements BiometricAuth {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences sharedPreferences;

  setUpAll(() {
    S.current = const S();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    sharedPreferences = await SharedPreferences.getInstance();
  });

  group("AuthService.isPinDue", () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final nowMs = now.millisecondsSinceEpoch;
    const hourMs = 60 * 60 * 1000;

    bool due(int? lastAuthMs, PinCodeRequiredDuration interval) =>
        AuthService.isPinDue(lastAuthMs: lastAuthMs, interval: interval, now: now);

    test("oneHour boundary is exact to the millisecond, without truncation", () {
      expect(due(nowMs - hourMs + 1, PinCodeRequiredDuration.oneHour), isFalse);
      expect(due(nowMs - hourMs, PinCodeRequiredDuration.oneHour), isTrue);
      expect(due(nowMs - hourMs - 1, PinCodeRequiredDuration.oneHour), isTrue);
      expect(due(nowMs, PinCodeRequiredDuration.oneHour), isFalse);
    });

    test("always requires the PIN even right after a successful entry", () {
      expect(due(nowMs, PinCodeRequiredDuration.always), isTrue);
    });

    test("absent, non-positive and future anchors fail closed", () {
      for (final interval in PinCodeRequiredDuration.values) {
        expect(due(null, interval), isTrue);
        expect(due(0, interval), isTrue);
        expect(due(-1, interval), isTrue);
        expect(due(nowMs + 1000, interval), isTrue);
      }
    });
  });

  group("PinCodeRequiredDuration.deserialize", () {
    test("known values round-trip", () {
      for (final duration in PinCodeRequiredDuration.values) {
        expect(PinCodeRequiredDuration.deserialize(raw: duration.value), duration);
        expect(PinCodeRequiredDuration.tryDeserialize(raw: duration.value), duration);
      }
    });

    test("unknown values fail closed to always instead of throwing", () {
      expect(PinCodeRequiredDuration.deserialize(raw: 999), PinCodeRequiredDuration.always);
      expect(PinCodeRequiredDuration.deserialize(raw: -5), PinCodeRequiredDuration.always);
      expect(PinCodeRequiredDuration.tryDeserialize(raw: 999), isNull);
    });
  });

  group("AuthService.requireAuth / saveLastAuthTime", () {
    late _MockSecureStorage secureStorage;
    late _MockSettingsStore settingsStore;
    late AuthService authService;

    setUp(() {
      secureStorage = _MockSecureStorage();
      settingsStore = _MockSettingsStore();
      when(() => settingsStore.pinTimeOutDuration).thenReturn(PinCodeRequiredDuration.oneHour);
      authService = AuthService(
        secureStorage: secureStorage,
        sharedPreferences: sharedPreferences,
        settingsStore: settingsStore,
        authenticationStore: AuthenticationStore(),
        appStore: _MockAppStore(),
        resetService: _MockResetService(),
        walletList: [],
      );
      // The mirror is process-wide (AuthService is a factory); start clean.
      authService.invalidateLastAuthCache();
    });

    void stubStoredAnchor(String? value) {
      when(() => secureStorage.read(key: any(named: "key"))).thenAnswer((_) async => value);
    }

    test("missing, corrupt and future stored anchors require the PIN", () async {
      stubStoredAnchor(null);
      expect(await authService.requireAuth(), isTrue);

      stubStoredAnchor("not-a-timestamp");
      expect(await authService.requireAuth(), isTrue);

      final future = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
      stubStoredAnchor(future.toString());
      expect(await authService.requireAuth(), isTrue);
    });

    test("a storage read failure requires the PIN", () async {
      when(() => secureStorage.read(key: any(named: "key")))
          .thenAnswer((_) => Future<String?>.error(StateError("storage unavailable")));

      expect(await authService.requireAuth(), isTrue);
    });

    test("the in-memory mirror covers a pending write", () async {
      // The persisted anchor is long past the timeout; only the mirror set by
      // saveLastAuthTime can explain a "no PIN due" answer while the write
      // is still in flight.
      stubStoredAnchor("1");
      final writeCompleter = Completer<void>();
      when(() => secureStorage.write(key: any(named: "key"), value: any(named: "value")))
          .thenAnswer((_) => writeCompleter.future);

      var saveCompleted = false;
      final save = authService.saveLastAuthTime().then((_) => saveCompleted = true);

      expect(await authService.requireAuth(), isFalse);
      expect(saveCompleted, isFalse);

      writeCompleter.complete();
      await save;
      expect(saveCompleted, isTrue);
      expect(await authService.requireAuth(), isFalse);
    });

    test("the mirror is shared across instances (AuthService is a factory)", () async {
      // The instance that records the PIN entry is not the one Root asks:
      // a per-instance mirror would be invisible to the reader and demand
      // the PIN again while the anchor write is still pending/failed.
      stubStoredAnchor("1");
      when(() => secureStorage.write(key: any(named: "key"), value: any(named: "value")))
          .thenAnswer((_) => Future<void>.error(StateError("storage unavailable")));

      AuthService anotherInstance() => AuthService(
            secureStorage: secureStorage,
            sharedPreferences: sharedPreferences,
            settingsStore: settingsStore,
            authenticationStore: AuthenticationStore(),
            appStore: _MockAppStore(),
            resetService: _MockResetService(),
            walletList: [],
          );

      await anotherInstance().saveLastAuthTime();
      expect(await authService.requireAuth(), isFalse);

      // Invalidation (wipe routes) is likewise process-wide.
      anotherInstance().invalidateLastAuthCache();
      expect(await authService.requireAuth(), isTrue);
    });

    test("a hung write times out instead of blocking unlock success", () async {
      stubStoredAnchor("1");
      final writeCompleter = Completer<void>();
      when(() => secureStorage.write(key: any(named: "key"), value: any(named: "value")))
          .thenAnswer((_) => writeCompleter.future);
      final service = AuthService(
        secureStorage: secureStorage,
        sharedPreferences: sharedPreferences,
        settingsStore: settingsStore,
        authenticationStore: AuthenticationStore(),
        appStore: _MockAppStore(),
        resetService: _MockResetService(),
        walletList: [],
        lastAuthWriteTimeout: const Duration(milliseconds: 50),
      );

      // Completes via the timeout even though the write never lands; the
      // synchronous mirror still covers this process.
      await service.saveLastAuthTime();
      expect(await service.requireAuth(), isFalse);

      writeCompleter.complete();
    });

    test("invalidating the mirror fails closed when no anchor is stored", () async {
      // Simulates the wipe routes (duress / keychain loss): secure storage
      // is deleted and the mirror must not survive it in this process.
      stubStoredAnchor(null);
      when(() => secureStorage.write(key: any(named: "key"), value: any(named: "value")))
          .thenAnswer((_) async {});

      await authService.saveLastAuthTime();
      expect(await authService.requireAuth(), isFalse);

      authService.invalidateLastAuthCache();
      expect(await authService.requireAuth(), isTrue);
    });

    test("a failed write is swallowed and the mirror still applies in-process", () async {
      stubStoredAnchor("1");
      when(() => secureStorage.write(key: any(named: "key"), value: any(named: "value")))
          .thenAnswer((_) => Future<void>.error(StateError("storage unavailable")));

      await authService.saveLastAuthTime();

      expect(await authService.requireAuth(), isFalse);
    });
  });

  group("AuthViewModel.auth", () {
    testWidgets("does not report success until the anchor write completes", (tester) async {
      final authService = _MockAuthService();
      final writeCompleter = Completer<void>();
      when(() => authService.authenticate(any())).thenAnswer((_) async => true);
      when(() => authService.saveLastAuthTime()).thenAnswer((_) => writeCompleter.future);
      final viewModel = AuthViewModel(
        authService,
        sharedPreferences,
        _MockSettingsStore(),
        _MockBiometricAuth(),
      );

      var authCompleted = false;
      final auth = viewModel.auth(password: "1234").then((_) => authCompleted = true);
      await tester.pump();

      expect(viewModel.state, isNot(isA<ExecutedSuccessfullyState>()));
      expect(authCompleted, isFalse);

      writeCompleter.complete();
      await auth;
      await tester.pump();

      expect(authCompleted, isTrue);
      expect(viewModel.state, isA<ExecutedSuccessfullyState>());
    });
  });
}
