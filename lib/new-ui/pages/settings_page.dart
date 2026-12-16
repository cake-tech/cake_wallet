import "package:cake_wallet/core/auth_service.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_selector.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/modal_navigator.dart";
import "package:cake_wallet/new-ui/pages/coin_control_page.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/src/widgets/picker.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cake_wallet/view_model/settings/connection_sync_view_model.dart";
import "package:cw_core/account_wallet.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

bool _alwaysVisible(DashboardViewModel _) => true;

bool _hasLightning(DashboardViewModel vm) => vm.hasLightning;

bool _hasSilentPayments(DashboardViewModel vm) => vm.hasSilentPayments;

bool _hasPayjoin(DashboardViewModel vm) => vm.hasPayjoin;

bool _hasMweb(DashboardViewModel vm) => vm.hasMweb;

bool _hasWalletConnect(DashboardViewModel vm) => vm.hasWalletConnect;

bool _hasAccounts(DashboardViewModel vm) =>
    vm.wallet is AccountWallet && vm.wallet.hasAccountsSupport;

bool _hasCoinControl(DashboardViewModel vm) => vm.wallet.hasCoinControl;

bool _requiresKeyImageSync(DashboardViewModel vm) =>
    vm.wallet.type == WalletType.monero &&
    [HardwareWalletType.cupcake, HardwareWalletType.trezor].contains(vm.wallet.hardwareWalletType);

class SettingsListItem {
  const SettingsListItem(
    this.iconPath,
    this.title,
    this.route, {
    this.isCore = false,
    this.requireAuth = false,
    this.use2fa = _neverUse2fa,
    this.condition = _alwaysVisible,
    this.routeArgs,
    this.routeArgsBuilder,
    this.testId,
  });

  static bool _neverUse2fa(DashboardViewModel _) => false;

  final String iconPath;
  final String title;
  final String route;
  final bool isCore;
  final Object? routeArgs;
  final Object? Function(DashboardViewModel)? routeArgsBuilder;
  final bool requireAuth;
  final bool Function(DashboardViewModel) use2fa;
  final bool Function(DashboardViewModel) condition;
  final String? testId;
}

class SettingsSectionData {
  const SettingsSectionData(
    this.title,
    this.titleIconPath,
    this.groups, {
    this.titleColor,
    this.headerSpacing = 16,
  });

  final String title;
  final String titleIconPath;
  final Map<String, List<ListItem>> groups;
  final Color? titleColor;
  final double headerSpacing;
}

class WalletSettingsResolver {
  const WalletSettingsResolver();

  String titleFor(WalletType walletType, S strings, {ChainInfo? addedNetwork}) =>
      "${addedNetwork?.name ?? walletTypeToString(walletType)} ${strings.settings_title}".trim();

  String iconPathFor(WalletType walletType, {ChainInfo? addedNetwork}) => switch (walletType) {
        WalletType.robinhood => "assets/new-ui/crypto_full_icons/robinhood.svg",
        WalletType.evm => addedNetwork?.iconPath ?? "",
        _ => "assets/new-ui/network_icons/${walletType.name.toLowerCase()}.svg",
      };

  List<List<SettingsListItem>> resolveSections(DashboardViewModel viewModel) {
    final visibleItems = <SettingsListItem>[
      SettingsListItem(
        "assets/new-ui/settings_row_icons/accounts.svg",
        viewModel.wallet.type == WalletType.bitcoin ? S.current.accounts_onchain : S.current.accounts,
        Routes.walletAccountsPage,
        testId: "settings_page_wallet_accounts_row_key",
        isCore: true,
        condition: _hasAccounts,
        routeArgsBuilder: (vm) => vm,
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/nodes.svg",
        S.current.nodes,
        Routes.manageNodes,
        testId: "settings_page_manage_nodes_row_key",
        isCore: true,
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/coin-control.svg",
        S.current.coin_control_settings,
        Routes.unspentCoinsList,
        testId: "settings_page_unspent_coins_list_row_key",
        isCore: true,
        condition: _hasCoinControl,
        routeArgs: const CoinControlPageArgs(canEdit: false),
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/lightning_username.svg",
        "Lightning ${S.current.username}",
        Routes.lightningUsernamePage,
        testId: "settings_page_lightning_username_row_key",
        condition: _hasLightning,
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/silent-payments.svg",
        S.current.silent_payments,
        Routes.silentPaymentsSettings,
        testId: "settings_page_silent_payments_settings_row_key",
        condition: _hasSilentPayments,
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/payjoin.svg",
        S.current.payjoin,
        Routes.payjoinSettings,
        condition: _hasPayjoin,
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/mweb.svg",
        S.current.litecoin_mweb,
        Routes.mwebSettings,
        testId: "settings_page_mweb_settings_row_key",
        condition: _hasMweb,
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/wc.svg",
        S.current.walletConnect,
        Routes.walletConnectConnectionsListing,
        testId: "settings_page_wallet_connect_connections_listing_row_key",
        condition: _hasWalletConnect,
      ),
      SettingsListItem(
        "assets/new-ui/settings_row_icons/sync-balance.svg",
        S.current.resync_device,
        Routes.syncKeyImagesDevices,
        testId: "settings_page_sync_key_images_devices_row_key",
        routeArgs: const {"export-outputs": "export-outputs"},
        condition: _requiresKeyImageSync,
      ),
    ].where((item) => item.condition(viewModel)).toList();

    final coreItems = visibleItems.where((item) => item.isCore).toList();
    final featureItems = visibleItems.where((item) => !item.isCore).toList();

    return [
      if (coreItems.isNotEmpty) coreItems,
      if (featureItems.isNotEmpty) featureItems,
    ];
  }
}

class SettingsPageSectionsResolver {
  const SettingsPageSectionsResolver();

  List<SettingsListItem> walletGeneral(S strings) => [
        SettingsListItem(
          'assets/new-ui/settings_row_icons/privacy.svg',
          strings.privacy,
          Routes.privacyPage,
          testId: "settings_page_privacy_row_key",
        ),
        SettingsListItem(
          'assets/new-ui/settings_row_icons/seed.svg',
          strings.recovery_and_keys,
          Routes.showKeysDisclaimer,
          testId: "settings_page_show_keys_disclaimer_row_key",
        ),
        SettingsListItem(
          'assets/new-ui/settings_row_icons/other.svg',
          strings.other,
          Routes.otherSettingsPage,
          testId: "settings_page_other_settings_row_key",
        ),
      ];

  List<SettingsListItem> appSettings() => [
        SettingsListItem(
          "assets/new-ui/settings_row_icons/connections.svg",
          S.current.connections,
          Routes.connectionSync,
          testId: "settings_page_connection_sync_row_key",
        ),
        SettingsListItem(
          "assets/new-ui/settings_row_icons/display.svg",
          S.current.display,
          Routes.displaySettingsPage,
          testId: "settings_page_display_settings_row_key",
        ),
        SettingsListItem(
          "assets/new-ui/settings_row_icons/security.svg",
          S.current.security,
          Routes.securityBackupPage,
          testId: "settings_page_security_backup_row_key",
        ),
        SettingsListItem(
          "assets/new-ui/settings_row_icons/backup.svg",
          S.current.backup,
          Routes.backup,
          testId: "settings_page_backup_row_key",
          requireAuth: true,
          use2fa: (vm) => vm.settingsStore.shouldRequireTOTP2FAForAllSecurityAndBackupSettings,
        ),
      ];

  List<SettingsListItem> supportAndAbout(S strings) => [
        SettingsListItem(
          'assets/new-ui/settings_row_icons/support.svg',
          strings.settings_support,
          Routes.support,
          testId: "settings_page_support_row_key",
        ),
        SettingsListItem(
          'assets/new-ui/settings_row_icons/info.svg',
          strings.about,
          Routes.aboutPage,
          testId: "settings_page_about_row_key",
        ),
      ];
}

class NewSettingsPage extends StatelessWidget {
  const NewSettingsPage({
    super.key,
    required this.dashboardViewModel,
    required this.connectionSyncViewModel,
    required this.authService,
  });

  final DashboardViewModel dashboardViewModel;
  final ConnectionSyncViewModel connectionSyncViewModel;
  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    return ModalNavigator(
      parentContext: context,
      rootPage: SettingsMainPage(
        dashboardViewModel: dashboardViewModel,
        connectionSyncViewModel: connectionSyncViewModel,
        authService: authService,
      ),
    );
  }
}

class SettingsMainPage extends StatelessWidget {
  const SettingsMainPage({
    super.key,
    required this.dashboardViewModel,
    required this.connectionSyncViewModel,
    required this.authService,
  });

  static const _walletSettingsResolver = WalletSettingsResolver();
  static const _sectionsResolver = SettingsPageSectionsResolver();

  final DashboardViewModel dashboardViewModel;
  final ConnectionSyncViewModel connectionSyncViewModel;
  final AuthService authService;

  @override
  Widget build(BuildContext context) => Container(
        color: Theme.of(context).colorScheme.surface,
        child: Column(
          children: [
            ModalTopBar(
              testId: "settings_page_top_bar",
              title: S.of(context).settings_title,
              leadingIcon: const Icon(Icons.close),
              leadingSemanticLabel: S.of(context).close,
              onLeadingPressed: Navigator.of(context, rootNavigator: true).pop,
            ),
            Expanded(
              child: ListView(
                controller: ModalScrollController.of(context),
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 32) +
                    MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0),
                children: [
                  for (final (index, section) in _sections(context).indexed) ...[
                    if (index > 0) ...[
                      const SizedBox(height: 24),
                      Divider(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                      const SizedBox(height: 24),
                    ],
                    _SettingsSectionHeader(
                      iconPath: section.titleIconPath,
                      title: section.title,
                      foregroundColor: section.titleColor,
                    ),
                    SizedBox(height: section.headerSpacing),
                    for (final (groupIndex, group) in section.groups.entries.indexed) ...[
                      if (groupIndex > 0) const SizedBox(height: 24),
                      NewListSections(sections: {group.key: group.value}),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      );

  List<SettingsSectionData> _sections(BuildContext context) => [
        SettingsSectionData(
          dashboardViewModel.wallet.name,
          "assets/new-ui/wallet-setting.svg",
          {
            "wallet_type_settings": [
              ListItemRegularRow(
                keyValue: "wallet_type_settings",
                testId: "settings_page_wallet_settings_row_key",
                truncateLabel: true,
                label: _walletSettingsResolver.titleFor(
                  dashboardViewModel.wallet.type,
                  S.of(context),
                  addedNetwork: dashboardViewModel.addedNetwork,
                ),
                iconPath: dashboardViewModel.addedNetwork == null
                    ? _walletSettingsResolver.iconPathFor(dashboardViewModel.wallet.type)
                    : null,
                leadingWidget: dashboardViewModel.addedNetwork == null
                    ? null
                    : CakeImageWidget(
                        imageUrl: dashboardViewModel.addedNetwork?.iconPath,
                        width: 24,
                        height: 24,
                        isRoundedSquare: true,
                        isOutlined: true,
                        fallbackName: dashboardViewModel.addedNetwork?.name,
                      ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WalletSettingsPage(
                      dashboardViewModel: dashboardViewModel,
                      connectionSyncViewModel: connectionSyncViewModel,
                      authService: authService,
                    ),
                  ),
                ),
              ),
            ],
            "wallet_general": _buildRows(context, _sectionsResolver.walletGeneral(S.of(context))),
          },
          titleColor: Theme.of(context).colorScheme.primary,
          headerSpacing: 20,
        ),
        SettingsSectionData(
          S.of(context).app_settings,
          "assets/new-ui/cake-setting.svg",
          {
            "app_settings": _buildRows(context, _sectionsResolver.appSettings()),
            "support_and_about":
                _buildRows(context, _sectionsResolver.supportAndAbout(S.of(context))),
          },
        ),
      ];

  List<ListItem> _buildRows(BuildContext context, List<SettingsListItem> items) => items
      .where((item) => item.condition(dashboardViewModel))
      .map((item) => _buildRow(context, item))
      .toList();

  ListItemRegularRow _buildRow(BuildContext context, SettingsListItem item) => ListItemRegularRow(
        keyValue: item.route,
        testId: item.testId,
        truncateLabel: true,
        label: item.title,
        iconPath: item.iconPath,
        onTap: () => _openItem(context, item),
      );

  Future<void> _openItem(BuildContext context, SettingsListItem item) async {
    final arguments = item.routeArgsBuilder?.call(dashboardViewModel) ?? item.routeArgs;
    if (item.requireAuth) {
      await authService.authenticateAction(
        context,
        conditionToDetermineIfToUse2FA: item.use2fa(dashboardViewModel),
        route: item.route,
        arguments: arguments,
      );
      return;
    }

    await Navigator.of(context).pushNamed(item.route, arguments: arguments);
  }
}

class WalletSettingsPage extends StatelessWidget {
  const WalletSettingsPage({
    super.key,
    required this.dashboardViewModel,
    required this.connectionSyncViewModel,
    required this.authService,
  });

  static const _resolver = WalletSettingsResolver();

  final DashboardViewModel dashboardViewModel;
  final ConnectionSyncViewModel connectionSyncViewModel;
  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final sections = _resolver.resolveSections(dashboardViewModel);
    final addedNetwork = dashboardViewModel.addedNetwork;

    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        children: [
          ModalTopBar(
            testId: "wallet_settings_page_top_bar",
            title: _resolver.titleFor(
              dashboardViewModel.wallet.type,
              strings,
              addedNetwork: addedNetwork,
            ),
            titleLeadingWidget: CakeImageWidget(
              imageUrl: _resolver.iconPathFor(
                dashboardViewModel.wallet.type,
                addedNetwork: addedNetwork,
              ),
              width: 24,
              height: 24,
              isRoundedSquare: addedNetwork != null,
              isOutlined: addedNetwork != null,
              fallbackName: addedNetwork?.name,
            ),
            leadingIcon: const Icon(Icons.arrow_back_ios_new),
            leadingSemanticLabel: strings.seed_alert_back,
            onLeadingPressed: Navigator.of(context).pop,
          ),
          Expanded(
            child: ListView(
              controller: ModalScrollController.of(context),
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 32) +
                  MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0),
              children: [
                for (var index = 0; index < sections.length; index++) ...[
                  if (index > 0) const SizedBox(height: 24),
                  NewListSections(
                    sections: {
                      'wallet_settings_$index': sections[index]
                          .map(
                            (item) => ListItemRegularRow(
                              keyValue: item.route,
                              testId: item.testId,
                              truncateLabel: true,
                              label: item.title,
                              iconPath: item.iconPath,
                              onTap: () => _openItem(context, item),
                            ),
                          )
                          .toList(),
                    },
                  ),
                ],
                _ChainConnectionSettings(viewModel: connectionSyncViewModel),
                if (dashboardViewModel.wallet.type == WalletType.bitcoin) ...[
                  const SizedBox(height: 24),
                  Observer(
                    builder: (_) => NewListSections(
                      sections: {
                        "wallet_settings_amount_display": [
                          ListItemSelector(
                            keyValue: "wallet_settings_bitcoin_amount_display",
                            label: strings.bitcoin_amount_display,
                            options: [
                              dashboardViewModel.settingsStore.displayAmountsInSatoshi.title,
                            ],
                            onTap: () => _showBitcoinAmountDisplayPicker(context),
                          ),
                        ],
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showBitcoinAmountDisplayPicker(BuildContext context) async {
    const items = BitcoinAmountDisplayMode.all;

    await showPopUp<void>(
      context: context,
      builder: (_) => Picker(
        items: items,
        selectedAtIndex: items.indexOf(dashboardViewModel.settingsStore.displayAmountsInSatoshi),
        mainAxisAlignment: MainAxisAlignment.start,
        onItemSelected: dashboardViewModel.setDisplayAmountsInSatoshi,
        displayItem: (mode) => mode.title,
        isSeparated: false,
      ),
    );
  }

  Future<void> _openItem(BuildContext context, SettingsListItem item) async {
    final arguments = item.routeArgsBuilder?.call(dashboardViewModel) ?? item.routeArgs;
    if (item.requireAuth) {
      await authService.authenticateAction(
        context,
        conditionToDetermineIfToUse2FA: item.use2fa(dashboardViewModel),
        route: item.route,
        arguments: arguments,
      );
      return;
    }

    await Navigator.of(context).pushNamed(item.route, arguments: arguments);
  }
}

class _ChainConnectionSettings extends StatelessWidget {
  const _ChainConnectionSettings({required this.viewModel});

  final ConnectionSyncViewModel viewModel;

  @override
  Widget build(BuildContext context) => Observer(
        builder: (_) {
          final items = <ListItem>[
            if (viewModel.canUseBlinkProtection)
              ListItemToggle(
                keyValue: "can_use_blink_protection",
                label: S.of(context).use_blink_protection,
                value: viewModel.useBlinkProtection,
                onChanged: viewModel.setUseBlinkProtection,
              ),
            if (viewModel.canUseEtherscan)
              ListItemToggle(
                keyValue: "can_use_etherscan",
                label: S.of(context).etherscan_history,
                value: viewModel.useEtherscan,
                onChanged: viewModel.setUseEtherscan,
              ),
            if (viewModel.canUsePolygonScan)
              ListItemToggle(
                keyValue: "can_use_polygonscan",
                label: S.of(context).polygonscan_history,
                value: viewModel.usePolygonScan,
                onChanged: viewModel.setUsePolygonScan,
              ),
            if (viewModel.canUseBaseScan)
              ListItemToggle(
                keyValue: "can_use_basescan",
                label: S.of(context).basescan_history,
                value: viewModel.useBaseScan,
                onChanged: viewModel.setUseBaseScan,
              ),
            if (viewModel.canUseRobinhoodScan)
              ListItemToggle(
                keyValue: "can_use_robinhoodscan",
                label: S.of(context).robinhoodscan_history,
                value: viewModel.useRobinhoodScan,
                onChanged: viewModel.setUseRobinhoodScan,
              ),
            if (viewModel.canUseArbiScan)
              ListItemToggle(
                keyValue: "can_use_arbiscan",
                label: S.of(context).arbiscan_history,
                value: viewModel.useArbiScan,
                onChanged: viewModel.setUseArbiScan,
              ),
            if (viewModel.canUseBscScan)
              ListItemToggle(
                keyValue: "can_use_bscscan",
                label: S.of(context).bscscan_history,
                value: viewModel.useBscScan,
                onChanged: viewModel.setUseBscScan,
              ),
            if (viewModel.canUseEvmScan)
              ListItemToggle(
                keyValue: "can_use_evm_scan",
                label: S.of(context).explorer_history,
                value: viewModel.useEvmScan,
                onChanged: viewModel.setUseEvmScan,
              ),
            if (viewModel.canUseTronGrid)
              ListItemToggle(
                keyValue: "can_use_trongrid",
                label: S.of(context).trongrid_history,
                value: viewModel.useTronGrid,
                onChanged: viewModel.setUseTronGrid,
              ),
            if (viewModel.canUseMempoolFeeAPI)
              ListItemToggle(
                keyValue: "enable_mempool_api",
                label: S.of(context).enable_mempool_api,
                value: viewModel.useMempoolFeeAPI,
                onChanged: (isEnabled) => _onMempoolFeeApiChanged(context, isEnabled),
              ),
            if (viewModel.hasPowNodes)
              ListItemRegularRow(
                keyValue: "manage_pow_nodes",
                label: S.of(context).manage_pow_nodes,
                onTap: () => Navigator.of(context).pushNamed(Routes.managePowNodes),
              ),
            if (viewModel.hasRescan)
              ListItemRegularRow(
                keyValue: "rescan",
                label: S.of(context).rescan,
                onTap: () => Navigator.of(context).pushNamed(Routes.rescan),
              ),
          ];

          if (items.isEmpty) {
            return const SizedBox.shrink();
          }

          return Padding(
            padding: const EdgeInsets.only(top: 24),
            child: NewListSections(sections: {"wallet_settings_connections": items}),
          );
        },
      );

  Future<void> _onMempoolFeeApiChanged(BuildContext context, bool isEnabled) async {
    if (!isEnabled) {
      final isConfirmed = await showPopUp<bool>(
        context: context,
        builder: (dialogContext) => AlertWithTwoActions(
          alertTitle: S.of(dialogContext).warning,
          alertContent: S.of(dialogContext).disable_fee_api_warning,
          rightButtonText: S.of(dialogContext).confirm,
          leftButtonText: S.of(dialogContext).cancel,
          actionRightButton: () => Navigator.of(dialogContext).pop(true),
          actionLeftButton: () => Navigator.of(dialogContext).pop(false),
        ),
      );

      if (isConfirmed != true) {
        return;
      }
    }

    viewModel.setUseMempoolFeeAPI(isEnabled);
  }
}

class _SettingsSectionHeader extends StatelessWidget {
  const _SettingsSectionHeader({
    required this.iconPath,
    required this.title,
    this.foregroundColor,
  });

  final String iconPath;
  final String title;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final color = foregroundColor ?? Theme.of(context).colorScheme.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          CakeImageWidget(
            imageUrl: iconPath,
            height: 20,
            width: 20,
            colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
