import "dart:async";

import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/modern_button.dart';
import 'package:cake_wallet/src/screens/pin_code/pin_code.dart';
import 'package:cake_wallet/src/screens/pin_code/pin_code_widget.dart';
import 'package:cake_wallet/src/widgets/alert_with_two_actions.dart';
import 'package:cake_wallet/view_model/auth_state.dart';
import 'package:cake_wallet/view_model/auth_view_model.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

typedef OnAuthenticationFinished = void Function(bool, AuthPageState);

abstract class AuthPageState<T extends StatefulWidget> extends State<T> {
  Future<void> close({String? route, dynamic arguments}) async {
    if (!mounted) {
      return;
    }

    if (route != null) {
      unawaited(Navigator.of(context).pushReplacementNamed(route, arguments: arguments));
    } else {
      Navigator.of(context).pop();
    }
  }
}

class AuthPage extends StatefulWidget {
  AuthPage(
    this.authViewModel, {
    required this.onAuthenticationFinished,
    this.closable = true,
    this.checkKeychainRestored = false,
  });

  final AuthViewModel authViewModel;
  final OnAuthenticationFinished onAuthenticationFinished;
  final bool closable;

  /// Only the cold-start login page sets this; in-app PIN prompts can't reach that state.
  final bool checkKeychainRestored;

  @override
  AuthPageState createState() => AuthPagePinCodeStateImpl();
}

class AuthPagePinCodeStateImpl extends AuthPageState<AuthPage> {
  final _pinCodeKey = GlobalKey<PinCodeState>();
  ReactionDisposer? _reaction;

  @override
  void initState() {
    _reaction ??= reaction((_) => widget.authViewModel.state, (ExecutionState state) {
      if (state is ExecutedSuccessfullyState) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onAuthenticationFinished(true, this);
        });
      }

      if (state is FailureState || state is AuthenticationBanned) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _pinCodeKey.currentState?.clear();
          widget.onAuthenticationFinished(false, this);
        });
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Checked before the PIN pad or biometrics are used: neither can work when this device has
      // none of the Keychain secrets (e.g. it was set up from an iCloud backup).
      if (widget.checkKeychainRestored && await widget.authViewModel.isKeychainNotRestored()) {
        if (mounted) {
          _showKeychainNotRestoredAlert();
        }
        return;
      }

      if (widget.authViewModel.isBiometricalAuthenticationAllowed) {
        await Future<void>.delayed(Duration(milliseconds: 100));
        await widget.authViewModel.biometricAuth();
      }
    });

    super.initState();
  }

  void _showKeychainNotRestoredAlert() {
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (dialogContext) => AlertWithTwoActions(
        alertTitle: S.of(dialogContext).keychain_not_restored_title,
        alertContent: S.of(dialogContext).keychain_not_restored_content,
        leftButtonText: S.of(dialogContext).cancel,
        rightButtonText: S.of(dialogContext).restore_recover,
        alertBarrierDismissible: false,
        actionLeftButton: () => entry
          ..remove()
          ..dispose(),
        actionRightButton: () {
        // we have to do this crap because there's no Navigator above this widget
          entry
            ..remove()
            ..dispose();
          unawaited(widget.authViewModel.resetAfterKeychainLoss());
        },
      ),
    );
    Overlay.of(context).insert(entry);
  }

  @override
  void dispose() {
    _reaction?.reaction.dispose();
    super.dispose();
  }

  String _title(BuildContext context) => switch (widget.authViewModel.state) {
        IsExecutingState() || ExecutedSuccessfullyState() => S.of(context).authentication,
        FailureState(:final error) => S.of(context).failed_authentication(error),
        AuthenticationBanned(:final error) => S.of(context).failed_authentication(error),
        _ => S.of(context).enter_your_pin,
      };

  bool get _isError =>
      widget.authViewModel.state is FailureState ||
      widget.authViewModel.state is AuthenticationBanned;

  @override
  Widget build(BuildContext context) => Container(
        color: Theme.of(context).colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.only(top: 16.0),
          child: Scaffold(
            appBar: CupertinoNavigationBar(
                leading: widget.closable
                    ? ModernButton(
                        size: 36,
                        icon: Icon(Icons.close),
                        onPressed: Navigator.of(context).pop,
                        semanticLabel: S.of(context).close,
                        iconColor: Theme.of(context).colorScheme.onSurfaceVariant)
                    : Container(),
                backgroundColor: Theme.of(context).colorScheme.surface,
                border: null),
            resizeToAvoidBottomInset: false,
            body: Observer(
              builder: (context) => PinCode(
                (pin, _) => widget.authViewModel.auth(password: pin),
                (_) => widget.authViewModel.clearError(),
                widget.authViewModel.pinLength,
                false,
                _pinCodeKey,
                title: _title(context),
                titleColor: _isError ? Theme.of(context).colorScheme.error : null,
              ),
            ),
          ),
        ),
      );
}
