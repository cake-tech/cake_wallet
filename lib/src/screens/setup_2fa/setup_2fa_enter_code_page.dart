import 'dart:async';

import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/core/totp_request_details.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/view_model/auth_state.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:flutter/material.dart';

import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/screens/setup_2fa/widgets/popup_cancellable_alert.dart';
import 'package:cake_wallet/src/widgets/base_text_form_field.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/set_up_2fa_viewmodel.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

import '../../../routes.dart';

typedef OnTotpAuthenticationFinished = void Function(bool, TotpAuthCodePageState);

class TotpAuthCodePage extends StatefulWidget {
  TotpAuthCodePage(
    this.setup2FAViewModel, {
    required this.totpArguments,
  });

  final Setup2FAViewModel setup2FAViewModel;

  final TotpAuthArgumentsModel totpArguments;

  @override
  TotpAuthCodePageState createState() => TotpAuthCodePageState();
}

class TotpAuthCodePageState extends State<TotpAuthCodePage> {
  ReactionDisposer? _reaction;

  @override
  void initState() {
    if (widget.totpArguments.onTotpAuthenticationFinished != null) {
      _reaction ??= reaction((_) => widget.setup2FAViewModel.state, (ExecutionState state) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (state is ExecutedSuccessfullyState) {
            widget.totpArguments.onTotpAuthenticationFinished!(true, this);
          }

          if (state is FailureState) {
            printV(state.error);
            widget.totpArguments.onTotpAuthenticationFinished!(false, this);
          }

          if (state is AuthenticationBanned) {
            widget.totpArguments.onTotpAuthenticationFinished!(false, this);
          }
        });
      });
    }

    super.initState();
  }

  @override
  void dispose() {
    _reaction?.reaction.dispose();
    super.dispose();
  }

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

  @override
  Widget build(BuildContext context) {
    final isClosable = widget.totpArguments.isClosable ?? true;

    // When not closable (wallet access lock), block the system back gesture too,
    // otherwise popping this route skips the 2FA check.
    return PopScope(
      canPop: isClosable,
      child: Scaffold(
        body: TOTPEnterCode(
          setup2FAViewModel: widget.setup2FAViewModel,
          isForSetup: widget.totpArguments.isForSetup ?? false,
          isClosable: isClosable,
        ),
      ),
    );
  }
}

class TOTPEnterCode extends StatefulWidget {
  const TOTPEnterCode({
    required this.setup2FAViewModel,
    required this.isForSetup,
    required this.isClosable,
  });

  final Setup2FAViewModel setup2FAViewModel;
  final bool isForSetup;
  final bool isClosable;

  @override
  State<TOTPEnterCode> createState() => _TOTPEnterCodeState();
}

class _TOTPEnterCodeState extends State<TOTPEnterCode> {
  final totpController = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    totpController.addListener(() {
      widget.setup2FAViewModel.enteredOTPCode = totpController.text;
      if (_error != null) {
        setState(() => _error = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            ModalTopBar(
              title: widget.isForSetup ? S.current.setup_2fa : S.current.verify_with_2fa,
              leadingIcon: widget.isClosable ? Icon(Icons.arrow_back_ios_new) : null,
              // Same-size placeholder keeps the bar's height so the title still shows.
              leadingWidget:
                  widget.isClosable ? null : SizedBox.square(dimension: ModalTopBar.buttonSize),
              leadingSemanticLabel: widget.isClosable ? S.current.seed_alert_back : null,
              onLeadingPressed: Navigator.of(context).pop,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                ),
                child: Column(
                  children: [
                    BaseTextFormField(
                      textAlign: TextAlign.left,
                      hintText: S.current.totp_code,
                      controller: totpController,
                      keyboardType: TextInputType.number,
                      placeholderTextStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 16,
                          ),
                    ),
                    if (_error != null)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                          ),
                        ),
                      ),
                    SizedBox(height: 16),
                    Text(
                      S.current.please_fill_totp,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            height: 1.2,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                      textAlign: TextAlign.center,
                    ),
                    Spacer(),
                    Observer(
                      builder: (context) {
                        return PrimaryButton(
                          isDisabled: widget.setup2FAViewModel.enteredOTPCode.length != 8,
                          onPressed: () async {
                            final result = await widget.setup2FAViewModel
                                .totp2FAAuth(totpController.text, widget.isForSetup);
                            final bannedState =
                                widget.setup2FAViewModel.state is AuthenticationBanned;

                            if (!widget.isForSetup) {
                              if (result) {
                                widget.setup2FAViewModel.success();
                              } else if (context.mounted) {
                                setState(() => _error =
                                    _textDisplayedInPopupOnResult(result, bannedState, context));
                              }
                              return;
                            }

                            await showPopUp<void>(
                              context: context,
                              builder: (BuildContext context) {
                                return PopUpCancellableAlertDialog(
                                  contentText:
                                      _textDisplayedInPopupOnResult(result, bannedState, context),
                                  actionButtonText: S.of(context).ok,
                                  buttonAction: () {
                                    result ? widget.setup2FAViewModel.success() : null;
                                    if (widget.isForSetup && result) {
                                      Navigator.pop(context);
                                      // Navigator.of(context)
                                      //     .popAndPushNamed(Routes.modify2FAPage);
                                    } else {
                                      Navigator.of(context).pop(result);
                                    }
                                  },
                                );
                              },
                            );
                            if (widget.isForSetup && result) {
                              if (context.mounted) {
                                Navigator.pushReplacementNamed(context, Routes.modify2FAPage);
                              }
                            }
                          },
                          text: S.of(context).continue_text,
                          color: Theme.of(context).colorScheme.primary,
                          textColor: Theme.of(context).colorScheme.onPrimary,
                        );
                      },
                    ),
                    SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _textDisplayedInPopupOnResult(bool result, bool bannedState, BuildContext context) {
    switch (result) {
      case true:
        return widget.isForSetup ? S.current.totp_2fa_success : S.current.totp_verification_success;
      case false:
        if (bannedState) {
          final state = widget.setup2FAViewModel.state as AuthenticationBanned;
          return S.of(context).failed_authentication(state.error);
        } else {
          return S.current.totp_2fa_failure;
        }
    }
  }
}
