import "package:cake_wallet/entities/spark_exit_choice.dart";
import "package:cake_wallet/new-ui/modal_navigator.dart";
import "package:cake_wallet/new-ui/pages/spark_exit/spark_exit_info_page.dart";
import "package:cake_wallet/new-ui/pages/spark_exit/spark_exit_page.dart";
import "package:cake_wallet/new-ui/viewmodels/spark_exit/spark_exit_controller.dart";
import "package:cake_wallet/new-ui/widgets/send_page/l2_action_wallet_selector.dart";
import "package:cake_wallet/new-ui/widgets/send_page/transaction_priority_picker_sheet.dart";
import "package:cake_wallet/view_model/contact_list/contact_list_view_model.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cake_wallet/view_model/wallet_switcher_view_model.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class SparkExitFlow {
  static const _heightFactor = 0.9;

  static Future<SparkExitChoice?> show(
    BuildContext context, {
    required SendViewModel sendViewModel,
    required ContactListViewModel contactListViewModel,
    required WalletSwitcherViewModel walletSwitcherViewModel,
    required VoidCallback onWithdraw,
  }) {
    int feeRate() =>
        sendViewModel.bitcoinFeeRateFor(sendViewModel.feesViewModel.transactionPriority);

    return showMaterialModalBottomSheet<SparkExitChoice>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => FractionallySizedBox(
        heightFactor: _heightFactor,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: ModalNavigator(
            parentContext: modalContext,
            rootPage: Builder(
              builder: (pageContext) {
                void openExit({
                  required String? destination,
                  required SparkExitController controller,
                }) => Navigator.of(pageContext).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => Material(
                      child: SparkExitPage(
                        controller: controller,
                        destination: destination,
                        currencySymbol: sendViewModel.selectedCryptoCurrencySymbol,
                        pickFeeRate: (context) => TransactionPriorityPickerSheet.show(
                          context,
                          feesViewModel: sendViewModel.feesViewModel,
                          walletType: sendViewModel.walletType,
                          onPrioritySelected: () async {},
                        ),
                        onConfirmed: Navigator.of(modalContext).pop,
                      ),
                    ),
                  ),
                );

                return Material(
                  child: SparkExitInfoPage(
                    feeRate: feeRate,
                    quoteExit: (feeRate, leafIds, destination) => sendViewModel.quoteUnilateralExit(
                      feeRate: feeRate,
                      destination: destination,
                      leafIds: leafIds,
                    ),
                    mergeLeaves: sendViewModel.mergeLeavesForUnilateralExit,
                    canReachSparkOperators: sendViewModel.canReachSparkOperators,
                    onWithdraw: () {
                      Navigator.of(modalContext).pop();
                      onWithdraw();
                    },
                    onClose: Navigator.of(modalContext).pop,
                    onContinue: ({required isRebuild, required controller}) {
                      if (isRebuild) {
                        openExit(destination: null, controller: controller);
                        return;
                      }

                      Navigator.of(pageContext).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => Material(
                            child: L2ActionWalletSelector(
                              showOtherWallets: false,
                              action: L2Actions.withdraw,
                              sendViewModel: sendViewModel,
                              contactListViewModel: contactListViewModel,
                              walletSwitcherViewModel: walletSwitcherViewModel,
                              onSendInitiated: () => openExit(
                                destination: sendViewModel.outputs.first.address,
                                controller: controller,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
