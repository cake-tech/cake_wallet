import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/src/screens/auth/auth_page.dart';
import 'package:cake_wallet/src/screens/wallet_unlock/wallet_unlock_arguments.dart';
import 'package:cake_wallet/src/widgets/base_text_form_field.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/utils/responsive_layout_util.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:cake_wallet/view_model/wallet_unlock_view_model.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

class WalletUnlockPage extends StatefulWidget {
  WalletUnlockPage(
      this.walletUnlockViewModel, this.onAuthenticationFinished, this.authPasswordHandler,
      {required this.closable});

  final WalletUnlockViewModel walletUnlockViewModel;
  final OnAuthenticationFinished onAuthenticationFinished;
  final AuthPasswordHandler? authPasswordHandler;
  final bool closable;

  @override
  State<StatefulWidget> createState() => WalletUnlockPageState();
}

class WalletUnlockPageState extends AuthPageState<WalletUnlockPage> {
  WalletUnlockPageState() : _passwordController = TextEditingController();

  final TextEditingController _passwordController;
  final _backArrowImageDarkTheme = Image.asset('assets/images/close_button.png');
  ReactionDisposer? _reaction;
  void Function()? _passwordControllerListener;

  @override
  void initState() {
    _reaction ??= reaction((_) => widget.walletUnlockViewModel.state, (ExecutionState state) {
      if (state is ExecutedSuccessfullyState) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onAuthenticationFinished(true, this);
        });
      }

      if (state is FailureState) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onAuthenticationFinished(false, this);
        });
      }
    });

    _passwordControllerListener =
        () => widget.walletUnlockViewModel.setPassword(_passwordController.text);

    if (_passwordControllerListener != null) {
      _passwordController.addListener(_passwordControllerListener!);
    }

    super.initState();
  }

  @override
  void dispose() {
    _reaction?.reaction.dispose();

    if (_passwordControllerListener != null) {
      _passwordController.removeListener(_passwordControllerListener!);
    }

    _passwordController.dispose();

    super.dispose();
  }

  Future<void> _unlockWallet() async {
    if (widget.walletUnlockViewModel.state is IsExecutingState) {
      return;
    }

    FocusScope.of(context).unfocus();

    if (widget.authPasswordHandler != null) {
      try {
        await widget.authPasswordHandler!(widget.walletUnlockViewModel.password);
        widget.walletUnlockViewModel.success();
      } catch (e) {
        widget.walletUnlockViewModel.failure(e);
      }
      return;
    }

    await widget.walletUnlockViewModel.unlock();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CupertinoNavigationBar(
          leading: widget.closable
              ? Container(
                  padding: EdgeInsets.only(top: 10),
                  child: SizedBox(
                    height: 37,
                    width: 37,
                    child: InkWell(
                      onTap: () {
                        if (context.mounted && Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        }
                      },
                      child: _backArrowImageDarkTheme,
                    ),
                  ))
              : Container(),
          backgroundColor: Theme.of(context).colorScheme.surface,
          border: null),
      resizeToAvoidBottomInset: false,
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ResponsiveLayoutUtilBase.kDesktopMaxWidthConstraint,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      widget.walletUnlockViewModel.walletName,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                            fontSize: 24,
                            fontWeight: FontWeight.w500,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                    ),
                    SizedBox(height: 24),
                    Form(
                      child: BaseTextFormField(
                        key: ValueKey('enter_wallet_password'),
                        onChanged: (value) => null,
                        onSubmit: (_) async {
                          await _unlockWallet();
                        },
                        controller: _passwordController,
                        textAlign: TextAlign.center,
                        obscureText: true,
                        textStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(
                              fontSize: 20.0,
                              fontWeight: FontWeight.w600,
                            ),
                        placeholderTextStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(
                              fontSize: 18.0,
                              fontWeight: FontWeight.w500,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                        hintText: S.of(context).enter_wallet_password,
                      ),
                    ),
                    Observer(
                      builder: (_) => switch (widget.walletUnlockViewModel.state) {
                        FailureState(:final error) => Semantics(
                            liveRegion: true,
                            child: Padding(
                              padding: EdgeInsets.only(top: 16),
                              child: Text(
                                S.of(context).failed_authentication(error),
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: Theme.of(context).colorScheme.error,
                                    ),
                              ),
                            ),
                          ),
                        _ => SizedBox.shrink(),
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                key: ValueKey('unlock'),
                padding: EdgeInsets.only(bottom: 24),
                child: Observer(
                  builder: (_) => LoadingPrimaryButton(
                    onPressed: _unlockWallet,
                    text: S.of(context).unlock,
                    color: Theme.of(context).colorScheme.primary,
                    textColor: Theme.of(context).colorScheme.onPrimary,
                    isLoading: widget.walletUnlockViewModel.state is IsExecutingState,
                    isDisabled: widget.walletUnlockViewModel.state is IsExecutingState,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
