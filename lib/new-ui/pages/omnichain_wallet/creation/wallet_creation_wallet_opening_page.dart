import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_event.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_state.dart";
import "package:cake_wallet/new-ui/widgets/floating_blur_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/image_widgets/wallet_icon_widget.dart";
import "package:cake_wallet/new-ui/widgets/new_search_bar.dart";
import "package:cake_wallet/src/screens/base_page.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

class WalletCreationOpeningPage extends BasePage {
  WalletCreationOpeningPage();

  @override
  String get title => S.current.new_wallet;

  @override
  void onClose(BuildContext context) => Navigator.of(context).maybePop();

  @override
  Widget body(BuildContext context) => const WalletCreationOpeningPageBody();
}

class WalletCreationOpeningPageBody extends StatefulWidget {
  const WalletCreationOpeningPageBody({super.key});

  @override
  State<WalletCreationOpeningPageBody> createState() => _WalletCreationOpeningPageBodyState();
}

class _WalletCreationOpeningPageBodyState extends State<WalletCreationOpeningPageBody> {
  final TextEditingController _searchController = TextEditingController();

  String _query = "";

  @override
  void initState() {
    super.initState();

    _searchController.addListener(
          () => setState(() => _query = _searchController.text.toLowerCase()),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  ListItemRegularRow _networkItem(WalletCreationState state, WalletType type) {
    final keyValue = 'open_network_${type.name}_button_key';
    final label = walletTypeToDisplayName(type);
    final iconPath = getCryptoCurrencyIconForWalletListItem(type);

    if (state is WalletCreationCreating) {
      final isOpening = type == state.request.primaryType;
      return ListItemRegularRow(
        keyValue: keyValue,
        label: label,
        showArrow: false,
        iconPath: iconPath,
        isEnabled: isOpening,
        trailingWidget: isOpening
            ? const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
            : null,
      );
    }

    return ListItemRegularRow(
      keyValue: keyValue,
      label: label,
      showArrow: false,
      iconPath: iconPath,
      onTap: () {
        final bloc = context.read<OmniChainWalletBloc>();
        bloc.add(OmniChainWalletPrimaryTypeSelected(type));
        bloc.add(OmniChainWalletGroupCreateRequested());
      },
    );
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<OmniChainWalletBloc, WalletCreationState>(
    builder: (context, state) {
      final isCreating = state is WalletCreationCreating;

      final types = switch (state) {
        WalletCreationOpeningNetwork(:final selectedTypes) => selectedTypes.toList(),
        WalletCreationCreating(:final request) => request.selectedTypes.toList(),
        _ => <WalletType>[],
      };
      final filteredTypes = types
          .where((type) => walletTypeToDisplayName(type).toLowerCase().contains(_query))
          .toList();

      final (groupName, walletIcon) = switch (state) {
        WalletCreationOpeningNetwork(:final groupName, :final walletIcon) => (
        groupName,
        walletIcon,
        ),
        WalletCreationCreating(:final request) => (request.groupName, request.walletIcon),
        _ => ("", null),
      };

      return PopScope(
        canPop: !isCreating,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  WalletIconAvatar(icon: walletIcon, size: 34, contentSize: 24),
                  const SizedBox(width: 8),
                  Text(
                    groupName,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Text(
                'Select a Network to Open',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              Expanded(
                child: Stack(
                  children: [
                    SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 112),
                      child: NewListSections(
                        sections: {
                          '': [
                            ...filteredTypes.map((type) => _networkItem(state, type)),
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
                            horizontalPadding: 0.0,
                            child: Row(
                              children: [
                                Flexible(
                                  flex: 5,
                                  fit: FlexFit.tight,
                                  child: NewSearchBar(controller: _searchController),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}