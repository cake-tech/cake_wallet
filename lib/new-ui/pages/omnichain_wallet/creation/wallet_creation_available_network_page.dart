import "dart:io";

import "package:cake_wallet/core/new_wallet_type_arguments.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_Item_checkbox.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/services/omnichain_wallet/omnichain_wallet_service.dart";
import "package:cake_wallet/new-ui/pages/omnichain_wallet/omnichain_creation_alerts.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_event.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_state.dart";
import "package:cake_wallet/new-ui/widgets/floating_blur_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/image_widgets/icon_claster_widget.dart";
import "package:cake_wallet/new-ui/widgets/new_search_bar.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/reactions/wallet_utils.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/base_page.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/src/widgets/primary_button.dart";
import "package:cake_wallet/wallet_types.g.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/hardware/device_connection_type.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

enum OmniChainNetworksMode { allNetworks, customize }

//TODO(serhii): Localize strings
abstract final class _Strings {
  static const pageTitle = "Wallet Networks";
  static const pageSubTitle = "Select Networks to use with your wallet";
  static const aboutNetwork = "About Network";
  static const allNetworks = "All Networks";
  static const recommended = "Recommended";
  static const customize = "Customize";
  static const networks = "Networks";
  static const howToChangeParagraphs = [
    "You can find the Network Selector on the top left corner of your wallet's homescreen.",
    "That way, you can easily change networks without having to navigate to a different tab on "
        "Cake Wallet.",
    "If you are familiar with Wallet Groups, this is an improved navigation for them.",
  ];
}

abstract final class _Assets {
  static const chains = "assets/new-ui/chains.svg";
  static const pencil = "assets/new-ui/pencil.svg";
  static const frameIcon = "assets/new-ui/frame_icon.svg";
  static const infoIcon = "assets/new-ui/info.svg";
  static const clusterIcons = [
    "assets/new-ui/bitcoin_cleanup_outline.svg",
    "assets/new-ui/monero_cleanup.svg",
    "assets/new-ui/ethereum_cleanup_outline.svg",
    "assets/new-ui/more_networks_outline.svg",
  ];
}

abstract final class _Keys {
  static const continueButton = ValueKey("new_wallet_continue_button_key");
  static const howToChangeLink = ValueKey("omnichain_how_to_change_networks_key");
  static const selectAll = ValueKey("omnichain_select_all_key");
  static const unselectAll = ValueKey("omnichain_unselect_all_key");
  static const allNetworksOption = "omnichain_all_networks_option";
  static const customizeOption = "omnichain_customize_option";
  static const networkSearch = ValueKey("omnichain_network_search_key");
}

class WalletCreationTypeSelectionPage extends BasePage {
  WalletCreationTypeSelectionPage({required this.newWalletTypeArguments});

  final NewWalletTypeArguments newWalletTypeArguments;

  @override
  String get title => _Strings.pageTitle;

  bool isSupportedHardwareWalletType(WalletType type) {
    final hardwareWalletType = newWalletTypeArguments.hardwareWalletType;
    if (hardwareWalletType == null) return true;

    return DeviceConnectionType.supportedConnectionTypes(
      type,
      hardwareWalletType,
      isIOS: Platform.isIOS,
    ).isNotEmpty;
  }

  @override
  Widget body(BuildContext context) {
    final flowWalletTypes = availableWalletTypes
        .where((type) => isBIP39Wallet(type) && isSupportedHardwareWalletType(type))
        .toList();

    return BlocProvider(
      create: (_) => OmniChainWalletBloc(
        allWalletTypes: flowWalletTypes.toSet(),
        creationService: getIt.get<OmniChainWalletCreationService>(),
      ),
      child: WalletCreationTypeSelectionPageBody(
        isCreate: newWalletTypeArguments.isCreate,
        availableWalletTypes: flowWalletTypes,
      ),
    );
  }
}

class WalletCreationTypeSelectionPageBody extends StatefulWidget {
  const WalletCreationTypeSelectionPageBody({
    required this.isCreate,
    required this.availableWalletTypes,
    this.onTypeSelected,
    super.key,
  });

  final bool isCreate;
  final List<WalletType> availableWalletTypes;
  final void Function(BuildContext, WalletType)? onTypeSelected;

  @override
  State<WalletCreationTypeSelectionPageBody> createState() =>
      _WalletCreationTypeSelectionPageBodyState();
}

class _WalletCreationTypeSelectionPageBodyState extends State<WalletCreationTypeSelectionPageBody> {
  OmniChainNetworksMode _mode = .allNetworks;
  final _searchController = TextEditingController();

  bool get _isCustomizing => _mode == .customize;

  OmniChainWalletBloc get _bloc => context.read<OmniChainWalletBloc>();

  @override
  void initState() {
    super.initState();
    _onSelectAll();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() => _bloc.add(OmniChainWalletSearchChanged(_searchController.text));

  void _onModeSelected(OmniChainNetworksMode mode) {
    setState(() => _mode = mode);
    if (mode == .allNetworks) {
      _searchController.clear();
      _onSelectAll();
    }
  }

  void _onTypeToggled(WalletType type, bool isSelected) =>
      _bloc.add(OmniChainWalletTypeToggled(type: type, isSelected: isSelected));

  void _onSelectAll() => _bloc.add(OmniChainWalletTypesSelected());

  void _onUnselectAll() => _bloc.add(OmniChainWalletTypesDeselected());

  Future<void> _continue() async {
    _bloc.add(OmniChainWalletChainSelectionConfirmed());

    await Navigator.of(context).pushNamed(Routes.walletCreationDetailsPage, arguments: _bloc);

    if (!mounted) return;
    _bloc.add(OmniChainWalletChainSelectionReopened());
    _onSearchChanged();
  }

  void _onCreationAborted(BuildContext context, WalletCreationState state) {
    final route = ModalRoute.of(context);
    Navigator.of(context).popUntil((current) => current == route);

    if (state case WalletCreationChainSelection(:final creationError?)) {
      showNetworkCreationError(context, creationError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return BlocConsumer<OmniChainWalletBloc, WalletCreationState>(
      listenWhen: (previous, current) =>
          previous is WalletCreationCreating && current is WalletCreationChainSelection,
      listener: _onCreationAborted,
      buildWhen: (_, current) => current is WalletCreationChainSelection,
      builder: (context, state) {
        if (state is! WalletCreationChainSelection) return const SizedBox.shrink();

        final canContinue = !_isCustomizing || state.hasAnySelected;

        return Stack(
          children: [
            SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const .fromLTRB(20, 24, 20, 112),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  const Center(
                    child: IconCluster(iconPaths: _Assets.clusterIcons, itemSize: 48, spacing: 8),
                  ),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const .symmetric(horizontal: 12),
                    child: Text(
                      _Strings.pageSubTitle,
                      textAlign: .center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _HowToChangeNetworksLink(
                    onTap: () => OmniChainHowToChangeNetworksSheet.show(context),
                  ),
                  const SizedBox(height: 24),
                  OmniChainNetworksModeSelector(
                    selectedMode: _mode,
                    onModeSelected: _onModeSelected,
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    alignment: .topCenter,
                    child: _isCustomizing
                        ? Padding(
                            padding: const .only(top: 24),
                            child: OmniChainNetworksList(
                              types: state.visibleTypes,
                              isSelected: state.isSelected,
                              onTypeToggled: _onTypeToggled,
                              onSelectAll: _onSelectAll,
                              onUnselectAll: _onUnselectAll,
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                ],
              ),
            ),
            Align(
              alignment: .bottomCenter,
              child: SafeArea(
                top: false,
                child: FloatingBlurWrapper(
                  child: Row(
                    spacing: 12,
                    children: [
                      if (_isCustomizing)
                        Expanded(
                          flex: 5,
                          child: NewSearchBar(
                            key: _Keys.networkSearch,
                            controller: _searchController,
                            height: 52,
                          ),
                        ),
                      Expanded(
                        flex: 2,
                        child: PrimaryButton(
                          key: _Keys.continueButton,
                          onPressed: _continue,
                          text: S.of(context).continue_text,
                          color: theme.colorScheme.primary,
                          textColor: theme.colorScheme.onPrimary,
                          borderRadius: BorderRadius.circular(24),
                          isDisabled: !canContinue,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HowToChangeNetworksLink extends StatelessWidget {
  const _HowToChangeNetworksLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return GestureDetector(
      key: _Keys.howToChangeLink,
      onTap: onTap,
      behavior: .opaque,
      child: Row(
        mainAxisAlignment: .center,
        spacing: 6,
        children: [
          Text(
            _Strings.aboutNetwork,
            style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary),
          ),
          CakeImageWidget(imageUrl: _Assets.infoIcon,color: theme.colorScheme.primary),
        ],
      ),
    );
  }
}

class OmniChainNetworksModeSelector extends StatelessWidget {
  const OmniChainNetworksModeSelector({
    required this.selectedMode,
    required this.onModeSelected,
    super.key,
  });

  final OmniChainNetworksMode selectedMode;
  final ValueChanged<OmniChainNetworksMode> onModeSelected;

  @override
  Widget build(BuildContext context) {
    final iconColor = Theme.of(context).colorScheme.onSurfaceVariant;

    return NewListSections(
      sections: {
        "": [
          ListItemRegularRow(
            keyValue: _Keys.allNetworksOption,
            onTap: () => onModeSelected(.allNetworks),
            label: _Strings.allNetworks,
            subtitle: _Strings.recommended,
            iconPath: _Assets.chains,
            iconColor: iconColor,
            showArrow: false,
            leadingAccessory: selectedMode == .allNetworks,
          ),
          ListItemRegularRow(
            keyValue: _Keys.customizeOption,
            onTap: () => onModeSelected(.customize),
            label: _Strings.customize,
            iconPath: _Assets.pencil,
            iconColor: iconColor,
            showArrow: false,
            leadingAccessory: selectedMode == .customize,
          ),
        ],
      },
    );
  }
}

class OmniChainNetworksList extends StatelessWidget {
  const OmniChainNetworksList({
    required this.types,
    required this.isSelected,
    required this.onTypeToggled,
    this.onSelectAll,
    this.onUnselectAll,
    this.sectionTitle = _Strings.networks,
    super.key,
  });

  final List<WalletType> types;
  final bool Function(WalletType type) isSelected;
  final void Function(WalletType type, bool isSelected) onTypeToggled;
  final VoidCallback? onSelectAll;
  final VoidCallback? onUnselectAll;
  final String sectionTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actionStyle = TextStyle(color: theme.colorScheme.primary);

    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      children: [
        Row(
          mainAxisAlignment: .spaceBetween,
          children: [
            Text(
              sectionTitle,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurface),
            ),
            Row(
              spacing: 20,
              children: [
                if (onSelectAll != null)
                  GestureDetector(
                    key: _Keys.selectAll,
                    onTap: onSelectAll,
                    child: Text(S.of(context).select_all, style: actionStyle),
                  ),
                if (onUnselectAll != null)
                  GestureDetector(
                    key: _Keys.unselectAll,
                    onTap: onUnselectAll,
                    child: Text(S.of(context).unselect_all, style: actionStyle),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        NewListSections(
          sections: {
            "": [
              for (final type in types)
                ListItemCheckbox(
                  keyValue: "new_wallet_${type.name}_button_key",
                  iconPath: getNetworkIconForWalletListItem(type),
                  label: walletTypeToString(type),
                  subtitle: switch (walletTypeToDescription(type)) {
                    "" => null,
                    final description => description,
                  },
                  value: isSelected(type),
                  onChanged: (value) => onTypeToggled(type, value),
                ),
            ],
          },
        ),
      ],
    );
  }
}

class OmniChainHowToChangeNetworksSheet extends StatelessWidget {
  const OmniChainHowToChangeNetworksSheet({super.key});

  static Future<void> show(BuildContext context) => showCupertinoModalBottomSheet<void>(
    context: context,
    barrierColor: const Color(0x55000000),
    builder: (_) => const Material(child: OmniChainHowToChangeNetworksSheet()),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: .min,
      children: [
        ModalTopBar(
          title: _Strings.aboutNetwork,
          leadingIcon: const Icon(Icons.arrow_back_ios_new),
          onLeadingPressed: Navigator.of(context).pop,
          leadingSemanticLabel: S.of(context).close,
        ),
        Padding(
          padding: const .fromLTRB(20, 12, 20, 32),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              const FrameIconWidget(iconSize: 96),
              const SizedBox(height: 36),
              for (final paragraph in _Strings.howToChangeParagraphs)
                Padding(
                  padding: const .only(bottom: 16),
                  child: Text(paragraph, textAlign: .center, style: theme.textTheme.bodyMedium),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class FrameIconWidget extends StatelessWidget {
  const FrameIconWidget({super.key, this.iconSize = 48});

  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Container(
        padding: const .fromLTRB(12, 12, 18, 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLowest,
          borderRadius: .circular(999),
        ),
        child: Row(
          mainAxisSize: .min,
          spacing: 8,
          children: [
            CakeImageWidget(imageUrl: _Assets.frameIcon, height: iconSize, width: iconSize),
            Icon(Icons.keyboard_arrow_down, size: 36, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }
}
