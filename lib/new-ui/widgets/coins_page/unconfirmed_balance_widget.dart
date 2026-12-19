import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/monero/monero.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/zcash_manual_shield_modal.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/zcash_migration_modal.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cake_wallet/view_model/hardware_wallet/hardware_wallet_view_model.dart";
import "package:cake_wallet/zcash/zcash.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class UnconfirmedBalanceWidget extends StatelessWidget {
  const UnconfirmedBalanceWidget({
    super.key,
    required this.dashboardViewModel,
  });

  final DashboardViewModel dashboardViewModel;

  Future<void> _shield(BuildContext context) async {
    final wallet = dashboardViewModel.wallet;
    if (wallet.isHardwareWallet) {
      final hwVM = getIt<HardwareWalletViewModel>(param1: wallet.hardwareWalletType);
      final connectionEnsured = await hwVM.ensureDeviceConnection(context, wallet);
      if (!connectionEnsured) {
        return;
      }
      final pendingTx = await zcash!.createShieldingTransaction(wallet);
      if (pendingTx == null) {
        throw TransactionGenerationException(S.of(context).shield_amount_below_minimum);
      }
      await pendingTx.commit();
      return;
    }

    final pendingTx = await zcash!.createShieldingTransaction(wallet);
    if (pendingTx == null) {
      throw TransactionGenerationException(S.of(context).shield_amount_below_minimum);
    }
    final urstr = await pendingTx.commitUR();
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).pushNamed(Routes.urqrAnimatedPage, arguments: urstr);
  }

  @override
  Widget build(BuildContext context) {
    final currency = dashboardViewModel.wallet.currency;
    return Observer(builder: (_) {
      final requiresKeyImageSync = dashboardViewModel.requiresKeyImageSync;
      final show = requiresKeyImageSync ||
          dashboardViewModel.balanceViewModel
              .hasAdditionalBalance(dashboardViewModel.wallet.currency);
      final isIronwoodMigration = dashboardViewModel.isMigratingToIronwood;
      final requiresManualShield = dashboardViewModel.requiresManualShield;
      final _ = dashboardViewModel.balanceViewModel.balances;

      return AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: show
            ? Column(
                children: [
                  const SizedBox(height: 12, width: double.infinity),
                  Observer(builder: (context) {
                    final balance = dashboardViewModel.balanceViewModel.additionalBalance(currency);

                    if (requiresKeyImageSync) {
                      return UnconfirmedBalanceWarningRow(
                        title: S.of(context).balance_out_of_sync,
                        subtitle: S.of(context).resync_with_device(
                              dashboardViewModel.wallet.hardwareWalletType!.label,
                            ),
                        onTap: () => Navigator.of(context).pushNamed(
                          Routes.syncKeyImagesDevices,
                          arguments: monero!.exportOutputsUR(dashboardViewModel.wallet),
                        ),
                      );
                    }

                    if (requiresManualShield) {
                      return UnconfirmedBalanceWarningRow(
                        title: S.of(context).unshielded_funds_detected,
                        subtitle: S.of(context).shield_them_to_use_device,
                        onTap: () {
                          final modal = ZcashManualShieldModal(
                            balance: balance.toStringWithSymbol(),
                            onShield: () => _shield(context),
                          );
                          showMaterialModalBottomSheet(
                            backgroundColor: Colors.transparent,
                            context: context,
                            builder: (context) => modal,
                          );
                        },
                      );
                    }

                    return Container(
                      width: MediaQuery.sizeOf(context).width * 0.87,
                      height: 48,
                      decoration: RoundedDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () {
                            final modal = isIronwoodMigration
                                ? ZcashMigrationModal(
                                    hasContinue: false,
                                    balance: balance.toStringWithSymbol(),
                                  )
                                : UnconfirmedBalanceModal(
                                    balance: balance.toStringWithSymbol(),
                                    currencyIconPath: currency.iconPath ?? "",
                                  );
                            showMaterialModalBottomSheet(
                                backgroundColor: Colors.transparent,
                                context: context,
                                builder: (context) => modal);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  spacing: 12,
                                  children: [
                                    SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: isIronwoodMigration
                                          ? CupertinoActivityIndicator(
                                              color: Theme.of(context).colorScheme.primary,
                                            )
                                          : CircularProgressIndicator(
                                              strokeWidth: 2,
                                              backgroundColor: Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withAlpha(50),
                                              color: Theme.of(context).colorScheme.primary,
                                              value: dashboardViewModel.confirmationProgress,
                                            ),
                                    ),
                                    Row(
                                      spacing: 4,
                                      children: [
                                        MoneyText(
                                          balance,
                                          style: TextStyle(
                                            color: Theme.of(context).colorScheme.primary,
                                          ),
                                        ),
                                        Text(isIronwoodMigration
                                            ? S.of(context).migrating_to_ironwood
                                            : S.of(context).confirming),
                                      ],
                                    ),
                                  ],
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              )
            : const SizedBox(width: double.infinity),
      );
    });
  }
}

class UnconfirmedBalanceWarningRow extends StatelessWidget {
  const UnconfirmedBalanceWarningRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        width: MediaQuery.sizeOf(context).width * 0.87,
        decoration: RoundedDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: RoundedBorder(borderRadius: BorderRadius.circular(16)),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 24,
                    color: context.customColors.warningOutlineColor,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class UnconfirmedBalanceModal extends StatelessWidget {
  const UnconfirmedBalanceModal({super.key, required this.balance, required this.currencyIconPath});

  final String balance;
  final String currencyIconPath;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: RoundedDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 20,
          children: [
            ModalTopBar(
                testId: "unconfirmed_balance_widget_top_bar",
                title: S.of(context).balance_confirmation,
                leadingIcon: Icon(Icons.close),
                leadingSemanticLabel: S.of(context).close,
                onLeadingPressed: Navigator.of(context).pop),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                spacing: 20,
                children: [
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CakeImageWidget(imageUrl: currencyIconPath, height: 100, width: 100),
                      Container(
                        width: 36,
                        height: 36,
                        decoration: RoundedDecoration(
                            border:
                                Border.all(color: Theme.of(context).colorScheme.surface, width: 3),
                            borderRadius: BorderRadius.circular(12),
                            color: Colors.white),
                        child: Icon(
                          Icons.lock_outlined,
                          size: 24,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    "${balance} ${S.of(context).balance_confirmation_desc_1}\n\n${S.of(context).balance_confirmation_desc_2}\n\n${S.of(context).balance_confirmation_desc_3}",
                    style: TextStyle(fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  NewPrimaryButton(
                      onPressed: Navigator.of(context).pop,
                      text: S.of(context).close,
                      color: Theme.of(context).colorScheme.primary,
                      textColor: Theme.of(context).colorScheme.onPrimary),
                  SizedBox(),
                ],
              ),
            )
          ],
        ),
      ),
    );
  }
}
