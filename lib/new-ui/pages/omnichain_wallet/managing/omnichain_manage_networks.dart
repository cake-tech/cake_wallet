import "package:cake_wallet/entities/new_ui_entities/list_item/list_Item_checkbox.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/omnichain_wallet/omnichain_creation_alerts.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/managing/omnichain_wallet_managing_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/managing/omnichain_wallet_managing_event.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/managing/omnichain_wallet_managing_state.dart";
import "package:cake_wallet/new-ui/widgets/floating_blur_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/new_search_bar.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:fluttertoast/fluttertoast.dart";

class OmniChainManageNetworksMainPage extends StatefulWidget {
  const OmniChainManageNetworksMainPage({super.key});

  @override
  State<OmniChainManageNetworksMainPage> createState() => _OmniChainManageNetworksMainPageState();
}

class _OmniChainManageNetworksMainPageState extends State<OmniChainManageNetworksMainPage> {
  final TextEditingController _searchController = TextEditingController();

  String _query = "";

  static const _popularTypes = {
    WalletType.monero,
    WalletType.bitcoin,
    WalletType.ethereum,
    WalletType.solana,
    WalletType.base,
  };

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() =>
      setState(() => _query = _searchController.text.trim().toLowerCase());

  List<WalletType> _visibleNetworks(OmniChainWalletManagingState state) {
    final networks = {...state.availableNetworks, ...state.pendingNetworks}
        .where((type) => _query.isEmpty || walletTypeToString(type).toLowerCase().contains(_query))
        .toList();
    networks.sort((a, b) => walletTypeToString(a).compareTo(walletTypeToString(b)));
    return networks;
  }

  void _onNetworkTapped(WalletType type) =>
      context.read<OmniChainWalletManagingBloc>().add(OmniChainWalletManagingNetworkAdded(type));

  Future<void> _showToast(String msg) async {
    try {
      await Fluttertoast.showToast(
        msg: msg,
        backgroundColor: const Color.fromRGBO(0, 0, 0, 0.85),
      );
    } catch (_) {}
  }

  ListItem _networkItem(OmniChainWalletManagingState state, WalletType type, String keyPrefix) {
    final labelIcon = isEVMCompatibleChain(type) && type != WalletType.ethereum
        ? CryptoCurrency.eth.flatIconPath
        : null;
    final keyValue = "${keyPrefix}_${type.name}_button_key";
    final subtitle =
    walletTypeToDescription(type).isNotEmpty ? walletTypeToDescription(type) : null;

    if (state.networkStatuses[type]?.isPending ?? false) {
      return ListItemRegularRow(
        keyValue: keyValue,
        label: walletTypeToString(type),
        iconPath: getNetworkIconForWalletListItem(type),
        subtitle: subtitle,
        showArrow: false,
        isEnabled: false,
        trailingWidget: const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return ListItemCheckbox(
      keyValue: keyValue,
      label: walletTypeToString(type),
      labelIconPath: labelIcon,
      iconPath: getNetworkIconForWalletListItem(type),
      subtitle: subtitle,
      value: false,
      onChanged: (_) => _onNetworkTapped(type),
    );
  }

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<OmniChainWalletManagingBloc, OmniChainWalletManagingState>(
        listenWhen: (prev, curr) =>
        (curr.error != null && curr.error != prev.error) ||
            prev.pendingNetworks.any((type) => !curr.pendingNetworks.contains(type)),
        listener: (context, state) {
          if (state.error case final error?) {
            showNetworkCreationError(context, error);
            return;
          }
          _showToast("Network added");
        },
        builder: (context, state) {
          final networks = _visibleNetworks(state);
          final popularNetworks = networks.where(_popularTypes.contains).toList();
          final otherNetworks = networks.where((t) => !_popularTypes.contains(t)).toList();

          return Column(
            children: [
              ModalTopBar(
                title: "Manage networks",
                leadingIcon: const Icon(Icons.arrow_back_ios_new),
                leadingSemanticLabel: S.of(context).seed_alert_back,
                onLeadingPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Stack(
                    children: [
                      SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 88),
                        child: NewListSections(
                          showHeader: true,
                          sections: {
                            "Popular": [
                              ...popularNetworks.map(
                                    (t) => _networkItem(state, t, "manage_network_popular"),
                              ),
                            ],
                            "A to Z": [
                              ...otherNetworks.map(
                                    (t) => _networkItem(state, t, "manage_network"),
                              ),
                            ],
                          },
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: SafeArea(
                          top: false,
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: MediaQuery.of(context).viewInsets.bottom,
                            ),
                            child: FloatingBlurWrapper(
                              horizontalPadding: 0,
                              child: NewSearchBar(controller: _searchController, height: 40),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
}