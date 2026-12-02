import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/confirm_swiper.dart';
import 'package:cake_wallet/new-ui/widgets/hardware_wallet/proceed_on_device_message.dart';
import 'package:cake_wallet/new-ui/widgets/new_primary_button.dart';
import 'package:cake_wallet/new-ui/widgets/send_page/confirm_multisig_sheet.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/view_model/send/send_view_model.dart';
import 'package:cake_wallet/view_model/send/send_view_model_state.dart';
import 'package:cw_core/pending_transaction.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

class SendConfirmBottomWidget extends StatelessWidget {
  const SendConfirmBottomWidget({super.key, required this.sendViewModel});

  final SendViewModel sendViewModel;

  @override
  Widget build(BuildContext context) {
    return Observer(builder: (_) {
      return Center(
        child: AnimatedSize(
          alignment: Alignment.bottomCenter,
          duration: Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: 150),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: Container(
              key: ValueKey(sendViewModel.state.runtimeType),
              child: _buildBottomWidget(
                context,
                sendViewModel.state.runtimeType,
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildBottomWidget(BuildContext context, Type state) {
    switch (state) {
      case ExecutedSuccessfullyState:
        final pendingTransaction = sendViewModel.pendingTransaction;
        if (pendingTransaction is PendingMultisigTransaction) {
          return NewPrimaryButton(
            key: ValueKey("send_page_proceed_to_multisig_button_key"),
            onPressed: () => _showConfirmMultisigSheet(context, pendingTransaction),
            text: "Proceed to Multi-sig",
            image: Icon(
              Icons.hub_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.onPrimary,
            ),
            color: Theme.of(context).colorScheme.primary,
            textColor: Theme.of(context).colorScheme.onPrimary,
          );
        }
        return ConfirmSwiper(
            key: ValueKey("send_page_confirm_swiper_key"),
            onConfirmed: () {
              sendViewModel.commitTransaction(context);
            },
            swiperText: "${S.of(context).swipe_to_send}",
            accessibleNavigationModeButtonText: S.of(context).send);
      case IsExecutingState:
        return LoadingBottomWidget(
          text: "${S.of(context).generating_transaction}...",
        );
      case FailureState:
        return TransactionErrorActions(errorText: (sendViewModel.state as FailureState).error);
      case IsDeviceSigningResponseState:
        return LoadingBottomWidget(
          text: "${S.of(context).signing_transaction}...",
        );
      case IsAwaitingDeviceResponseState:
        return HardwareWalletProceedOnDeviceMessage(
          hardwareWalletType: sendViewModel.wallet.hardwareWalletType!,
          note: sendViewModel.walletType == WalletType.bitcoin &&
                  sendViewModel.wallet.hardwareWalletType == HardwareWalletType.trezor
              ? S.of(context).trezor_locktime_notice
              : null,
        );
      case TransactionCommitting:
        return LoadingBottomWidget(
          text: "${S.of(context).sending}...",
        );
      case TransactionCommitted:
        return const SizedBox.shrink();
      default:
        return const SizedBox.shrink();
    }
  }

  void _showConfirmMultisigSheet(BuildContext context, PendingMultisigTransaction transaction) {
    showModalBottomSheet<void>(
      isScrollControlled: true,
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => ConfirmMultisigSheet(
          threshold: transaction.multisigConfig.threshold,
          signers: transaction.multisigConfig.signers,
          signedSigners: transaction.signedSigners.toSet(),
          onSign: (signer) async {
            await transaction.signWithSigner(signer);
            setSheetState(() {});
          },
          onConfirm: () {
            Navigator.of(sheetContext).pop();
            sendViewModel.commitTransaction(context);
          },
        ),
      ),
    );
  }
}

class LoadingBottomWidget extends StatelessWidget {
  const LoadingBottomWidget({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    // One node per state so each step of the send is announced exactly once.
    return Semantics(
      container: true,
      liveRegion: true,
      label: text,
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 12,
        children: [
          CupertinoActivityIndicator(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          Text(
            text,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          )
        ],
      ),
    );
  }
}

class TransactionErrorActions extends StatelessWidget {
  const TransactionErrorActions({super.key, required this.errorText});

  final String errorText;

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 12,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          label: "${S.of(context).transaction_error}\n$errorText",
          excludeSemantics: true,
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer.withAlpha(64),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Column(
                spacing: 12,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 8,
                    children: [
                      CakeImageWidget(
                        imageUrl: "assets/new-ui/warning.svg",
                        height: 24,
                        width: 24,
                        colorFilter:
                            ColorFilter.mode(Theme.of(context).colorScheme.error, BlendMode.srcIn),
                      ),
                      Text(
                        S.of(context).transaction_error,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                            color: Theme.of(context).colorScheme.error),
                      )
                    ],
                  ),
                  Text(
                    errorText,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: Theme.of(context).colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
        Row(
          spacing: 8,
          children: [
            // Flexible(
            //   child: NewPrimaryButton(
            //       onPressed: () {},
            //       text: S.of(context).more_details,
            //       color: Theme.of(context).colorScheme.surfaceContainer,
            //       textColor: Theme.of(context).colorScheme.primary),
            // ),
            Flexible(
              child: NewPrimaryButton(
                  onPressed: Navigator.of(context).maybePop,
                  text: S.of(context).close,
                  color: Theme.of(context).colorScheme.primary,
                  textColor: Theme.of(context).colorScheme.onPrimary),
            ),
          ],
        )
      ],
    );
  }
}
