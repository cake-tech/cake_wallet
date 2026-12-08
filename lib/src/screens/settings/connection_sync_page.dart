import 'package:cake_wallet/entities/exchange_api_mode.dart';
import "package:cake_wallet/evm/evm.dart";
import 'package:cake_wallet/entities/fiat_api_mode.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_selector.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/modal_header.dart';
import 'package:cake_wallet/new-ui/widgets/modal_page_wrapper.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/widgets/alert_with_two_actions.dart';
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import 'package:cake_wallet/src/widgets/new_list_row/new_list_section.dart';
import 'package:cake_wallet/src/widgets/picker.dart';
import 'package:cake_wallet/utils/feature_flag.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/settings/connection_sync_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

class ConnectionSyncPage extends BasePage {
  ConnectionSyncPage(this._connectionSyncViewModel);

  @override
  bool get hideAppBar => true;

  final ConnectionSyncViewModel _connectionSyncViewModel;

  @override
  Widget body(BuildContext context) {
    return ModalPageWrapper(
      topBar: ModalTopBar(
          title: "",
          leadingIcon: Icon(Icons.arrow_back_ios_new),
          leadingSemanticLabel: S.of(context).seed_alert_back,
          onLeadingPressed: () => Navigator.of(context).pop()),
      header: ModalHeader(
          iconPath: "assets/new-ui/settings_row_icons/connections.svg",
          message: S.of(context).connections_desc,
          title: S.of(context).connections),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Observer(
              builder: (context) => NewListSections(sections: {
                    "": [
                      if (FeatureFlag.isInAppTorEnabled)
                        ListItemToggle(
                            keyValue: "enable_builtin_tor",
                            label: S.of(context).enable_builtin_tor,
                            value: _connectionSyncViewModel.builtinTor,
                            onChanged: (val) {
                              _connectionSyncViewModel.setBuiltinTor(val, context);
                            }),
                      ListItemToggle(
                          keyValue: "disable_automatic_exchange_status_updates",
                          label: S.of(context).disable_automatic_exchange_status_updates,
                          value: _connectionSyncViewModel.disableAutomaticExchangeStatusUpdates,
                          onChanged: (val) {
                            _connectionSyncViewModel.setDisableAutomaticExchangeStatusUpdates(val);
                          }),
                      if (_connectionSyncViewModel.canUseBlinkProtection)
                        ListItemToggle(
                            keyValue: "can_use_blink_protection",
                            label: S.of(context).use_blink_protection,
                            value: _connectionSyncViewModel.useBlinkProtection,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUseBlinkProtection(val);
                            }),
                      if (_connectionSyncViewModel.canUseEtherscan)
                        ListItemToggle(
                            keyValue: "can_use_etherscan",
                            label: S.of(context).etherscan_history,
                            value: _connectionSyncViewModel.useEtherscan,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUseEtherscan(val);
                            }),
                      if (_connectionSyncViewModel.canUsePolygonScan)
                        ListItemToggle(
                            keyValue: "can_use_polygonscan",
                            label: S.of(context).polygonscan_history,
                            value: _connectionSyncViewModel.usePolygonScan,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUsePolygonScan(val);
                            }),
                      if (_connectionSyncViewModel.canUseBaseScan)
                        ListItemToggle(
                            keyValue: "can_use_basescan",
                            label: S.of(context).basescan_history,
                            value: _connectionSyncViewModel.useBaseScan,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUseBaseScan(val);
                            }),
                      if (_connectionSyncViewModel.canUseRobinhoodScan)
                        ListItemToggle(
                            keyValue: "can_use_robinhoodscan",
                            label: S.of(context).robinhoodscan_history,
                            value: _connectionSyncViewModel.useRobinhoodScan,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUseRobinhoodScan(val);
                            }),
                      if (_connectionSyncViewModel.canUseArbiScan)
                        ListItemToggle(
                            keyValue: "can_use_arbiscan",
                            label: S.of(context).arbiscan_history,
                            value: _connectionSyncViewModel.useArbiScan,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUseArbiScan(val);
                            }),
                      if (_connectionSyncViewModel.canUseBscScan)
                        ListItemToggle(
                            keyValue: "can_use_bscscan",
                            label: S.of(context).bscscan_history,
                            value: _connectionSyncViewModel.useBscScan,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUseBscScan(val);
                            }),
                      for (final network in _connectionSyncViewModel.addedNetworks)
                        if (_connectionSyncViewModel.canUseEvmScan(network.chainId))
                          ListItemToggle(
                              keyValue: "use_evm_scan_${network.chainId}",
                              label: network.name,
                              subtitle: S.of(context).explorer_history,
                              value: _connectionSyncViewModel.useEvmScan(network.chainId),
                              onChanged: (val) {
                                _connectionSyncViewModel.setUseEvmScan(network.chainId, val);
                              }),
                      if (_connectionSyncViewModel.canUseTronGrid)
                        ListItemToggle(
                            keyValue: "can_use_trongrid",
                            label: S.of(context).trongrid_history,
                            value: _connectionSyncViewModel.useTronGrid,
                            onChanged: (val) {
                              _connectionSyncViewModel.setUseTronGrid(val);
                            }),
                      if (_connectionSyncViewModel.canUseMempoolFeeAPI)
                        ListItemToggle(
                            keyValue: "enable_mempool_api",
                            label: S.of(context).enable_mempool_api,
                            value: _connectionSyncViewModel.useMempoolFeeAPI,
                            onChanged: (bool isEnabled) async {
                              if (!isEnabled) {
                                final bool confirmation = await showPopUp<bool>(
                                        context: context,
                                        builder: (BuildContext context) {
                                          return AlertWithTwoActions(
                                              alertTitle: S.of(context).warning,
                                              alertContent: S.of(context).disable_fee_api_warning,
                                              rightButtonText: S.of(context).confirm,
                                              leftButtonText: S.of(context).cancel,
                                              actionRightButton: () =>
                                                  Navigator.of(context).pop(true),
                                              actionLeftButton: () =>
                                                  Navigator.of(context).pop(false));
                                        }) ??
                                    false;
                                if (confirmation) {
                                  _connectionSyncViewModel.setUseMempoolFeeAPI(isEnabled);
                                }
                                return;
                              }

                              _connectionSyncViewModel.setUseMempoolFeeAPI(isEnabled);
                            }),
                      if (FeatureFlag.isBackgroundSyncEnabled)
                        ListItemRegularRow(
                            keyValue: "background_sync",
                            label: S.of(context).background_sync,
                            onTap: () => Navigator.of(context).pushNamed(Routes.backgroundSync)),
                      if (_connectionSyncViewModel.hasPowNodes)
                        ListItemRegularRow(
                          keyValue: "manage_pow_nodes",
                          label: S.of(context).manage_pow_nodes,
                          onTap: () => Navigator.of(context).pushNamed(Routes.managePowNodes),
                        ),
                      ListItemSelector(
                          keyValue: "fiat_api",
                          label: S.of(context).fiat_api,
                          options: [_connectionSyncViewModel.fiatApiMode.title],
                          onTap: () async {
                            final items = FiatApiMode.all;

                            final selectedAtIndex =
                                items.indexOf(_connectionSyncViewModel.fiatApiMode);

                            await showPopUp<void>(
                              context: context,
                              builder: (_) => Picker(
                                items: items,
                                selectedAtIndex: selectedAtIndex,
                                mainAxisAlignment: MainAxisAlignment.start,
                                onItemSelected: (FiatApiMode fiatApiMode) {
                                  _connectionSyncViewModel.setFiatMode(fiatApiMode);
                                },
                                isSeparated: false,
                              ),
                            );
                          }),
                      ListItemSelector(
                          keyValue: "swap",
                          label: S.of(context).swap,
                          options: [_connectionSyncViewModel.exchangeStatus.title],
                          onTap: () async {
                            final items = ExchangeApiMode.all;

                            final selectedAtIndex =
                                items.indexOf(_connectionSyncViewModel.exchangeStatus);

                            await showPopUp<void>(
                              context: context,
                              builder: (_) => Picker(
                                items: items,
                                selectedAtIndex: selectedAtIndex,
                                mainAxisAlignment: MainAxisAlignment.start,
                                onItemSelected: (ExchangeApiMode mode) {
                                  _connectionSyncViewModel.setExchangeApiMode(mode);
                                },
                                isSeparated: false,
                              ),
                            );
                          }),
                      ListItemRegularRow(
                          keyValue: "domain_lookups",
                          label: S.of(context).domain_looks_up,
                          onTap: () => Navigator.of(context).pushNamed(Routes.domainLookupsPage)),
                      if (_connectionSyncViewModel.hasRescan)
                        ListItemRegularRow(
                            keyValue: "rescan",
                            label: S.of(context).rescan,
                            onTap: () => Navigator.of(context).pushNamed(Routes.rescan))
                    ],
                  })),
          if (evm != null) ...[
            const SizedBox(height: 24),
            NewListSections(
              sections: {
                "evm_networks": [
                  ListItemRegularRow(
                    keyValue: "connection_sync_custom_evm_networks",
                    label: S.of(context).custom_evm_networks,
                    leadingWidget: const CakeImageWidget(
                      imageUrl: "assets/new-ui/evm_network.svg",
                      width: 24,
                      height: 24,
                    ),
                    foregroundColor: Theme.of(context).colorScheme.primary,
                    onTap: () => _openEvmNetworks(context),
                  ),
                ],
              },
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openEvmNetworks(BuildContext context) async {
    if (evm!.getAddedChains().isEmpty) {
      final shouldContinue =
          await Navigator.of(context).pushNamed<bool>(Routes.addEvmNetworksDisclaimer);
      if (shouldContinue != true || !context.mounted) {
        return;
      }
    }

    await Navigator.of(context).pushNamed(Routes.manageEvmNetworks);
  }
}
