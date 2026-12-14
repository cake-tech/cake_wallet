import "package:cake_wallet/core/totp_request_details.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/src/screens/auth/auth_page.dart";
import "package:cake_wallet/src/screens/setup_2fa/setup_2fa_enter_code_page.dart";
import "package:cake_wallet/src/screens/wallet_unlock/wallet_unlock_arguments.dart";
import "package:cake_wallet/src/screens/wallet_unlock/wallet_unlock_page.dart";
import "package:cake_wallet/store/authentication_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/auth_view_model.dart";
import "package:flutter/widgets.dart";
import "package:mobx/mobx.dart";

class AppLock extends StatefulWidget {
  const AppLock({
    required this.authenticationStore,
    required this.settingsStore,
    required this.child,
  });

  final AuthenticationStore authenticationStore;
  final SettingsStore settingsStore;
  final Widget child;

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> {
  ReactionDisposer? _reaction;
  OverlayEntry? _entry;

  @override
  void initState() {
    super.initState();

    if (widget.authenticationStore.isLocked) {
      _entry = _createEntry();
    }

    _reaction = reaction(
      (_) => widget.authenticationStore.isLocked,
      (isLocked) => setState(() {
        if (isLocked) {
          _removeEntry();
          _entry = _createEntry();
        }
      }),
    );
  }

  @override
  void dispose() {
    _reaction?.call();
    _removeEntry();
    super.dispose();
  }

  OverlayEntry _createEntry() {
    final lockScreen = _LockScreen(
      authenticationStore: widget.authenticationStore,
      settingsStore: widget.settingsStore,
      isColdStart: widget.authenticationStore.state == AuthenticationState.installed,
    );

    return OverlayEntry(builder: (_) => lockScreen);
  }

  void _removeEntry() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }

  void _onFadeEnd() {
    if (!widget.authenticationStore.isLocked) {
      setState(_removeEntry);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeFocus(
        excluding: widget.authenticationStore.isLocked,
        child: ExcludeSemantics(
          excluding: widget.authenticationStore.isLocked,
          child: IgnorePointer(ignoring: widget.authenticationStore.isLocked, child: widget.child),
        ),
      ),
      if (_entry != null)
        ExcludeFocus(
          excluding: !widget.authenticationStore.isLocked,
          child: ExcludeSemantics(
            excluding: !widget.authenticationStore.isLocked,
            child: IgnorePointer(
              ignoring: !widget.authenticationStore.isLocked,
              child: AnimatedOpacity(
                opacity: widget.authenticationStore.isLocked ? 1 : 0,
                duration: widget.authenticationStore.isLocked
                    ? Duration.zero
                    : const Duration(milliseconds: 250),
                onEnd: _onFadeEnd,
                child: Overlay(key: ObjectKey(_entry), initialEntries: [_entry!]),
              ),
            ),
          ),
        ),
    ],
  );
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({
    required this.authenticationStore,
    required this.settingsStore,
    required this.isColdStart,
  });

  final AuthenticationStore authenticationStore;
  final SettingsStore settingsStore;
  final bool isColdStart;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  late final Widget _authPage = SettingsStoreBase.walletPasswordDirectInput
      ? getIt.get<WalletUnlockPage>(
          param1: WalletUnlockArguments(callback: _onAuthenticated),
          param2: false,
          instanceName: widget.isColdStart ? "wallet_unlock_loadable" : "wallet_unlock_verifiable",
        )
      : AuthPage(
          getIt.get<AuthViewModel>(),
          onAuthenticationFinished: _onAuthenticated,
          closable: false,
          checkKeychainRestored: widget.isColdStart,
        );

  Widget? _totpPage;

  void _onAuthenticated(bool isAuthenticated, AuthPageState _) {
    if (!isAuthenticated) {
      return;
    }

    if (!widget.settingsStore.useTOTP2FA ||
        !widget.settingsStore.shouldRequireTOTP2FAForAccessingWallet) {
      widget.authenticationStore.unlock();
      return;
    }

    setState(
      () => _totpPage = getIt.get<TotpAuthCodePage>(
        param1: TotpAuthArgumentsModel(
          isForSetup: false,
          isClosable: false,
          onTotpAuthenticationFinished: (isAuthenticated, _) {
            if (isAuthenticated) {
              widget.authenticationStore.unlock();
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: _totpPage ?? _authPage);
}
