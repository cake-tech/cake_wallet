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
                      if (FeatureFlag.isBackgroundSyncEnabled)
                        ListItemRegularRow(
                            keyValue: "background_sync",
                            label: S.of(context).background_sync,
                            onTap: () => Navigator.of(context).pushNamed(Routes.backgroundSync)),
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
