import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobx/mobx.dart';
import 'package:cake_wallet/view_model/auth_state.dart';
import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/entities/biometric_auth.dart';
import 'package:cake_wallet/store/settings_store.dart';

part 'auth_view_model.g.dart';

class AuthViewModel = AuthViewModelBase with _$AuthViewModel;

abstract class AuthViewModelBase with Store {
  AuthViewModelBase(
      this._authService, this._sharedPreferences, this._settingsStore, this._biometricAuth)
      : _failureCounter = 0,
        state = InitialExecutionState();

  static const maxFailedLogins = 3;
  static const banTimeout = 180; // 3 minutes
  final banTimeoutKey = S.current.auth_store_ban_timeout;

  @observable
  ExecutionState state;

  int get pinLength => _settingsStore.pinCodeLength;

  bool get isBiometricalAuthenticationAllowed => _settingsStore.allowBiometricalAuthentication;

  @observable
  int _failureCounter;

  final AuthService _authService;
  final BiometricAuth _biometricAuth;
  final SharedPreferences _sharedPreferences;
  final SettingsStore _settingsStore;

  @action
  Future<void> auth({required String password}) async {
    state = InitialExecutionState();
    final _banDuration = banDuration();

    if (_banDuration != null) {
      state = AuthenticationBanned(
          error: S.current.auth_store_banned_for +
              '${_banDuration.inMinutes}' +
              S.current.auth_store_banned_minutes);
      return;
    }

    state = IsExecutingState();
    final bool isSuccessfulAuthenticated;
    try {
      isSuccessfulAuthenticated = await _authService.authenticate(password);
    } on PinCodeUnreadableException catch (e) {
      final status = e.keychainStatus == null ? "" : " (OSStatus ${e.keychainStatus})";
      state = FailureState("${S.current.auth_store_pin_unreadable}$status");
      // unawaited(ExceptionHandler.onError(FlutterErrorDetails(exception: e, stack: s)));
      return;
    }

    if (isSuccessfulAuthenticated) {
      // Persist the new PIN-timeout anchor before reporting success, so a
      // resume racing the write cannot demand the PIN again right away.
      // Report it synchronously once the write lands (as biometricAuth
      // does): deferring to a post-frame callback would leave auth()
      // completed with the state still executing until some later frame
      // happens to run, and AuthPage already defers its own reaction.
      await _authService.saveLastAuthTime();
      state = ExecutedSuccessfullyState();
      _failureCounter = 0;
    } else {
      _failureCounter += 1;

      if (_failureCounter >= maxFailedLogins) {
        final banDuration = await ban();
        state = AuthenticationBanned(
            error: S.current.auth_store_banned_for +
                '${banDuration.inMinutes}' +
                S.current.auth_store_banned_minutes);
        return;
      }

      state = FailureState(S.current.auth_store_incorrect_password);
    }
  }

  Duration? banDuration() {
    final unbanTimestamp = _sharedPreferences.getInt(banTimeoutKey);

    if (unbanTimestamp == null) {
      return null;
    }

    final unbanTime = DateTime.fromMillisecondsSinceEpoch(unbanTimestamp);
    final now = DateTime.now();

    if (now.isAfter(unbanTime)) {
      return null;
    }

    return Duration(milliseconds: unbanTimestamp - now.millisecondsSinceEpoch);
  }

  Future<Duration> ban() async {
    final multiplier = _failureCounter - maxFailedLogins + 1;
    final timeout = (multiplier * banTimeout) * 1000;
    final unbanTimestamp = DateTime.now().millisecondsSinceEpoch + timeout;
    await _sharedPreferences.setInt(banTimeoutKey, unbanTimestamp);

    return Duration(milliseconds: timeout);
  }

  /// See [AuthService.isKeychainNotRestored].
  Future<bool> isKeychainNotRestored() => _authService.isKeychainNotRestored();

  /// An action so the wipe's store updates run inside a MobX batch.
  @action
  Future<void> resetAfterKeychainLoss() async {
    await _authService.resetAfterKeychainLoss();
  }

  @action
  Future<void> biometricAuth() async {
      if (await _biometricAuth.canCheckBiometrics() && await _biometricAuth.isAuthenticated()) {
        await _authService.saveLastAuthTime();
        state = ExecutedSuccessfullyState();
      } else {
        state = FailureState("Biometric authentication failed");
      }
  }
}
