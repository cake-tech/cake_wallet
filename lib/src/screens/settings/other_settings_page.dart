import 'package:cake_wallet/bitcoin/bitcoin.dart';
import "package:cake_wallet/ci_build_overlay.dart";
import "package:cake_wallet/core/auth_service.dart";
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_selector.dart';
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart";
import 'package:cake_wallet/entities/priority_for_wallet_type.dart';
import 'package:cake_wallet/generated/i18n.dart';
import "package:cake_wallet/main.dart";
import "package:cake_wallet/new-ui/pages/more_actions_modal.dart";
import "package:cake_wallet/new-ui/pages/spark_exit/spark_exit_flow.dart";
import 'package:cake_wallet/new-ui/widgets/modal_page_wrapper.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import "package:cake_wallet/new-ui/widgets/send_page/send_confirm_sheet.dart";
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/screens/dev/moneroc_cache_debug.dart';
import "package:cake_wallet/src/widgets/alert_with_one_action.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import 'package:cake_wallet/src/widgets/new_list_row/new_list_section.dart';
import 'package:cake_wallet/src/widgets/picker.dart';
import 'package:cake_wallet/utils/feature_flag.dart';
import 'package:cake_wallet/utils/share_util.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import "package:cake_wallet/view_model/contact_list/contact_list_view_model.dart";
import 'package:cake_wallet/view_model/settings/other_settings_view_model.dart';
import "package:cake_wallet/view_model/wallet_switcher_view_model.dart";
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/transaction_priority.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_core/db/sqlite.dart';
import 'package:flutter/material.dart';
import "package:flutter_mobx/flutter_mobx.dart";

class OtherSettingsPage extends BasePage {
  OtherSettingsPage(
    this._otherSettingsViewModel,
    this._authService,
    this._contactListViewModel,
    this._walletSwitcherViewModel,
  ) {
    if (_otherSettingsViewModel.sendViewModel.isElectrumWallet) {
      bitcoin!.updateFeeRates(_otherSettingsViewModel.sendViewModel.wallet);
    }
  }

  @override
  bool get hideAppBar => true;

  final OtherSettingsViewModel _otherSettingsViewModel;
  final AuthService _authService;
  final ContactListViewModel _contactListViewModel;
  final WalletSwitcherViewModel _walletSwitcherViewModel;

  @override
  Widget body(BuildContext context) {
    return ModalPageWrapper(
      topBar: ModalTopBar(
        title: S.of(context).other,
        leadingIcon: Icon(Icons.arrow_back_ios_new),
        leadingSemanticLabel: S.of(context).seed_alert_back,
        onLeadingPressed: () => Navigator.of(context).pop(),
      ),
      // header: ModalHeader(
      //     iconPath: "assets/new-ui/settings_row_icons/other.svg",
      //     message: "Other settings",
      //     title: S.of(context).other_settings),
      content: Observer(
          builder: (_) => NewListSections(sections: {
                "": [
                  if (_otherSettingsViewModel.displayTransactionPriority)
                    _otherSettingsViewModel.walletType == WalletType.bitcoin
                        ? ListItemSelector(
                            keyValue: "fee_priority",
                            label: S.of(context).settings_fee_priority,
                            options: [_otherSettingsViewModel.transactionPriority.title],
                            onTap: () async {
                              final items =
                                  priorityForWalletType(_otherSettingsViewModel.walletType);

                              var selectedAtIndex =
                                  items.indexOf(_otherSettingsViewModel.transactionPriority);
                              double sliderValue = _otherSettingsViewModel.customBitcoinFeeRate;

                              await showPopUp<void>(
                                context: context,
                                builder: (BuildContext context) {
                                  return StatefulBuilder(
                                    builder: (BuildContext context, StateSetter setState) {
                                      return Picker(
                                        items: items,
                                        displayItem: (TransactionPriority item) =>
                                            _otherSettingsViewModel.getDisplayBitcoinPriority(
                                                item, sliderValue.round()),
                                        selectedAtIndex: selectedAtIndex,
                                        customItemIndex:
                                            _otherSettingsViewModel.customPriorityItemIndex,
                                        maxValue:
                                            _otherSettingsViewModel.maxCustomFeeRate?.toDouble(),
                                        headerEnabled: false,
                                        closeOnItemSelected: false,
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        sliderValue: sliderValue,
                                        onSliderChanged: (double newValue) =>
                                            setState(() => sliderValue = newValue),
                                        onItemSelected: (TransactionPriority priority) {
                                          setState(() => selectedAtIndex = items.indexOf(priority));
                                          _otherSettingsViewModel.onDisplayBitcoinPrioritySelected
                                              .call(priority, sliderValue);
                                        },
                                      );
                                    },
                                  );
                                },
                              );
                              _otherSettingsViewModel.onDisplayBitcoinPrioritySelected
                                  .call(items[selectedAtIndex], sliderValue);
                            })
                        : ListItemSelector(
                            keyValue: "fee_priority",
                            label: S.of(context).settings_fee_priority,
                            options: [_otherSettingsViewModel.transactionPriority.title],
                            onTap: () async {
                              final selectedAtIndex =
                                  priorityForWalletType(_otherSettingsViewModel.walletType).indexOf(
                                _otherSettingsViewModel.transactionPriority,
                              );

                              await showPopUp<void>(
                                context: context,
                                builder: (_) => Picker(
                                  items: priorityForWalletType(_otherSettingsViewModel.walletType),
                                  displayItem: _otherSettingsViewModel.getDisplayPriority,
                                  selectedAtIndex: selectedAtIndex,
                                  mainAxisAlignment: MainAxisAlignment.start,
                                  onItemSelected: (TransactionPriority item) =>
                                      _otherSettingsViewModel.onDisplayBitcoinPrioritySelected
                                          .call(item, 0),
                                  isSeparated: false,
                                ),
                              );
                            },
                          ),
                  if (_otherSettingsViewModel.changeRepresentativeEnabled)
                    ListItemRegularRow(
                        keyValue: "change_rep",
                        label: S.of(context).change_rep,
                        onTap: () => Navigator.of(context).pushNamed(Routes.changeRep)),
                  if (_otherSettingsViewModel.changeHardwareWalletTypeEnabled)
                    ListItemRegularRow(
                      keyValue: "hardware_wallet_manufacturer",
                      label: "Hardware wallet manufacturer",
                      onTap: () => Navigator.of(context)
                          .pushNamed(Routes.restoreWalletFromHardwareWallet, arguments: {
                        "showUnavailable": false,
                        "availableHardwareWalletTypes": [
                          HardwareWalletType.cupcake,
                          HardwareWalletType.coldcard,
                          HardwareWalletType.seedsigner,
                        ],
                        "onSelect": (BuildContext context, HardwareWalletType hwType) async {
                          await _otherSettingsViewModel.onHardwareWalletTypeChanged(hwType);
                          Navigator.pop(context);
                        },
                      }),
                    ),
                  if (_otherSettingsViewModel.hasSignVerify)
                    ListItemRegularRow(
                        keyValue: "security_backup_page_sign_and_verify",
                        label: S.of(context).sign_verify_title,
                        onTap: () {
                          Navigator.of(context).pushNamed(Routes.signPage);
                        }),
                  if (_otherSettingsViewModel.hasSparkUnilateralExit)
                    ListItemRegularRow(
                      keyValue: "spark_unilateral_exit",
                      label: S.of(context).spark_unilateral_exit_title,
                      onTap: () => onSparkUnilateralExit(context),
                    ),
                ],
                "logging": [
                  if (_otherSettingsViewModel.isTrezorWallet)
                    ListItemRegularRow(
                      keyValue: "export_trezor_logs",
                      label: S.of(context).export_trezor_logs,
                      onTap: () => onExportTrezorLog(context),
                    ),
                  if (_otherSettingsViewModel.walletType == WalletType.bitcoin) ...[
                    if (_otherSettingsViewModel.hasLightning)
                      ListItemRegularRow(
                        keyValue: "export_lightning_logs",
                        label: S.of(context).export_lightning_logs,
                        onTap: () => onExportLNLog(context),
                      ),
                    if (_otherSettingsViewModel.hasPayjoin)
                      ListItemRegularRow(
                        keyValue: "export_payjoin_logs",
                        label: S.of(context).export_payjoin_logs,
                        onTap: () => onExportPJLog(context),
                      ),
                  ],
                ],
                "image_cache": [
                  ListItemRegularRow(
                  keyValue: "clear_image_cache",
                  label: S.of(context).clear_image_cache,
                  trailingText: _otherSettingsViewModel.imageCacheSizeText,
                  showArrow: false,
                  onTap: () => onClearImageCache(context),
                  ),
                ],
                "dev": FeatureFlag.hasDevOptions == false
                    ? []
                    : [
                        if (CiBuildOverlay.isCiBuild)
                          ListItemToggle(
                              keyValue: "[dev] show commit/branch overlay",
                              label: "[dev] show commit/branch overlay",
                              value: _otherSettingsViewModel.showCiBuildOverlay,
                              onChanged: (val) {
                                if (!val) {
                                  showPopUp(
                                      context: context,
                                      builder: (context) => AlertWithOneAction(
                                            alertTitle: "overlay disabled",
                                            alertContent:
                                                "don't send issue reports without the overlay, pretty please",
                                            buttonText: "okay",
                                            buttonAction: Navigator.of(context).pop,
                                          ));
                                }
                                _otherSettingsViewModel.setShowCiBuildOverlay(val);
                              }),
                        if (_otherSettingsViewModel.walletType == WalletType.monero)
                          ListItemRegularRow(
                              keyValue: "[dev] monero background sync",
                              label: "[dev] monero background sync",
                              onTap: () =>
                                  Navigator.of(context).pushNamed(Routes.devMoneroBackgroundSync)),
                        if ([WalletType.monero, WalletType.wownero, WalletType.zano]
                            .contains(_otherSettingsViewModel.walletType))
                          ListItemRegularRow(
                              keyValue: "[dev] xmr call profiler",
                              label: "[dev] xmr call profiler",
                              onTap: () =>
                                  Navigator.of(context).pushNamed(Routes.devMoneroCallProfiler)),
                        if ([WalletType.monero].contains(_otherSettingsViewModel.walletType))
                          ListItemRegularRow(
                              keyValue: '[dev] xmr wallet cache debug',
                              label: '[dev] xmr wallet cache debug',
                              onTap: () => Navigator.of(context)
                                  .pushNamed(Routes.devMoneroWalletCacheDebug)),
                        ListItemRegularRow(
                            keyValue: '[dev] shared preferences',
                            label: '[dev] shared preferences',
                            onTap: () =>
                                Navigator.of(context).pushNamed(Routes.devSharedPreferences)),
                        ListItemRegularRow(
                            keyValue: '[dev] secure storage preferences',
                            label: '[dev] secure storage preferences',
                            onTap: () =>
                                Navigator.of(context).pushNamed(Routes.devSecurePreferences)),
                        ListItemRegularRow(
                            keyValue: '[dev] socket health logs',
                            label: '[dev] socket health logs',
                            onTap: () =>
                                Navigator.of(context).pushNamed(Routes.devSocketHealthLogs)),
                        ListItemRegularRow(
                            keyValue: '[dev] network requests logs',
                            label: '[dev] network requests logs',
                            onTap: () =>
                                Navigator.of(context).pushNamed(Routes.devNetworkRequests)),
                        ListItemRegularRow(
                            keyValue: '[dev] exchange provider logs',
                            label: '[dev] exchange provider logs',
                            onTap: () =>
                                Navigator.of(context).pushNamed(Routes.devExchangeProviderLogs)),
                        ListItemRegularRow(
                            keyValue: '[dev] *QR tools',
                            label: '[dev] *QR tools',
                            onTap: () =>
                                Navigator.of(context).pushNamed(Routes.devExchangeProviderLogs)),
                        ListItemRegularRow(
                            keyValue: '[dev] browse sqlite db',
                            label: '[dev] browse sqlite db',
                            onTap: () async {
                              final data = await dumpDb();
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) =>
                                      JsonExplorerPage(data: data, title: 'sqlite db'),
                                ),
                              );
                            }),
                        ListItemRegularRow(
                            keyValue: '[dev] fake corrupt sqlite db',
                            label: '[dev] fake corrupt sqlite db',
                            onTap: () async {
                              final dbDebugMarker = await sqliteDebugMarkerFile();
                              dbDebugMarker.create();
                            }),
                      ]
              })),
    );
  }

  Future<void> onSparkUnilateralExit(BuildContext context) async {
    final sendViewModel = _otherSettingsViewModel.sendViewModel;

    final choice = await SparkExitFlow.show(
      context,
      sendViewModel: sendViewModel,
      contactListViewModel: _contactListViewModel,
      walletSwitcherViewModel: _walletSwitcherViewModel,
      onWithdraw: () => ExtraAction.showModal(
        context,
        ExtraAction.withdrawToOnChainPage(sendViewModel.wallet),
        heightFactor: ExtraAction.withdrawToOnChain.modalHeightFactor,
      ),
    );

    if (choice == null || !context.mounted) {
      return;
    }

    await _authService.authenticateAction(
      context,
      conditionToDetermineIfToUse2FA: sendViewModel.shouldDisplayTotp(),
      onAuthSuccess: (isAuthenticated) {
        if (!isAuthenticated) {
          return;
        }

        showModalBottomSheet<void>(
          useRootNavigator: true,
          isScrollControlled: true,
          isDismissible: false,
          enableDrag: false,
          context: navigatorKey.currentContext ?? context,
          backgroundColor: Colors.transparent,
          builder: (context) => SendConfirmSheet(
            title: S.of(context).spark_unilateral_exit_title,
            sendViewModel: sendViewModel,
          ),
        ).then((_) => sendViewModel.dismissTransaction());

        sendViewModel.createUnilateralExitTransaction(
          destination: choice.destination,
          feeRate: choice.feeRate,
          leafIds: choice.leafIds,
        );
      },
    );
  }

  Future<void> onClearImageCache(BuildContext context) async {
    final confirmed = await showPopUp<bool>(
      context: context,
      builder: (dialogContext) => AlertWithTwoActions(
        alertTitle: S.of(context).clear_image_cache,
        alertContent: S.of(context).clear_image_cache_confirmation,
        leftButtonText: S.of(context).cancel,
        rightButtonText: S.of(context).clear,
        actionLeftButton: () => Navigator.of(dialogContext).pop(false),
        actionRightButton: () => Navigator.of(dialogContext).pop(true),
      ),
    );

    if (confirmed == true) {
      await _otherSettingsViewModel.clearImageCache();
    }
  }

  Future<void> onExportLNLog(BuildContext context) async {
    final file = await _otherSettingsViewModel.getLightningLog();

    if (file != null && context.mounted) {
      await ShareUtil.shareFile(filePath: file.path, fileName: "Lightning.log", context: context);
    }
  }

  Future<void> onExportPJLog(BuildContext context) async {
    final file = await _otherSettingsViewModel.getPayjoinLog();

    if (file != null && context.mounted) {
      await ShareUtil.shareFile(filePath: file.path, fileName: "Payjoin.log", context: context);
    }
  }

  Future<void> onExportTrezorLog(BuildContext context) async {
    final file = await _otherSettingsViewModel.getTrezorLog();

    if (file != null && context.mounted) {
      await ShareUtil.shareFile(filePath: file.path, fileName: "Trezor.log", context: context);
    }
  }
}
