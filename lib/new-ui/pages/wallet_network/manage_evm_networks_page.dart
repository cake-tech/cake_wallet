import "dart:async";

import "package:bloc_presentation/bloc_presentation.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/wallet_network/network_page_scaffold.dart";
import "package:cake_wallet/new-ui/viewmodels/wallet_network/manage_evm_networks_bloc.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_search_field.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/wallet_network/chainlist_info_sheet.dart";
import "package:cake_wallet/new-ui/widgets/wallet_network/enable_network_dialog.dart";
import "package:cake_wallet/new-ui/widgets/wallet_network/evm_networks_explainer_sheet.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/widgets/alert_with_one_action.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import "package:cake_wallet/src/widgets/base_alert_dialog.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/src/widgets/standard_switch.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:cw_core/evm_network.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:intl/intl.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class ManageEvmNetworksPage extends StatelessWidget {
  const ManageEvmNetworksPage({required this.bloc, super.key});

  final ManageEvmNetworksBloc bloc;

  @override
  Widget build(BuildContext context) => BlocProvider<ManageEvmNetworksBloc>(
    create: (_) => bloc,
    child: const _ManageEvmNetworksBody(),
  );
}

class _ManageEvmNetworksBody extends StatefulWidget {
  const _ManageEvmNetworksBody();

  @override
  State<_ManageEvmNetworksBody> createState() => _ManageEvmNetworksBodyState();
}

class _ManageEvmNetworksBodyState extends State<_ManageEvmNetworksBody> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return NetworkPageScaffold(
      title: S.of(context).manage_evm_networks,
      trailingIcon: CakeImageWidget(
        key: const ValueKey("manage_evm_networks_add_manually_button_key"),
        imageUrl: "assets/new-ui/plus.svg",
        width: 24,
        height: 24,
        colorFilter: ColorFilter.mode(colors.primary, BlendMode.srcIn),
      ),
      trailingSemanticLabel: S.of(context).add_network,
      onTrailingPressed: () => _openDetails(null),
      body: BlocPresentationListener<ManageEvmNetworksBloc, ManageEvmNetworksPresentation>(
        listener: _onPresentation,
        child: Stack(
          children: [
            BlocBuilder<ManageEvmNetworksBloc, ManageEvmNetworksState>(
              builder: (context, state) => _NetworkList(
                state: state,
                onEdit: _openDetails,
                onToggle: (network, {required shouldEnable}) => context
                    .read<ManageEvmNetworksBloc>()
                    .add(NetworkToggleRequested(network, shouldEnable: shouldEnable)),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _FloatingSearch(controller: _searchController),
            ),
          ],
        ),
      ),
    );
  }

  void _onSearchChanged() => context.read<ManageEvmNetworksBloc>().add(
    ManageEvmNetworksSearchChanged(_searchController.text),
  );

  Future<void> _openDetails(EvmNetwork? network) async {
    await Navigator.of(context).pushNamed(Routes.evmNetworkDetails, arguments: network);

    if (mounted) {
      context.read<ManageEvmNetworksBloc>().add(const NetworksChanged());
    }
  }

  void _onPresentation(BuildContext context, ManageEvmNetworksPresentation event) {
    switch (event) {
      case EnableConfirmationRequested():
        unawaited(_confirmEnable(event.network));
      case BorrowedTickerConfirmationRequested():
        unawaited(_confirmBorrowedTicker(event.network));
      case RpcChainIdMismatchRefused():
        _showRefusal(
          S
              .of(context)
              .rpc_chain_id_mismatch(
                event.networkName,
                event.answeredChainId.toString(),
                event.expectedChainId.toString(),
              ),
        );
      case RpcNoAnswerRefused():
        _showRefusal(S.of(context).rpc_no_answer(event.networkName));
      case NetworkInUseRefused():
        _showRefusal(
          S
              .of(context)
              .network_used_cannot_disable(event.networkName, event.walletCount.toString()),
        );
      case NetworkToggleFailed():
        _showRefusal(event.message);
    }
  }

  Future<void> _confirmEnable(EvmNetwork network) async {
    final isConfirmed = await showPopUp<bool>(
      context: context,
      builder: (_) => EnableNetworkDialog(network: network),
    );

    if (!mounted) {
      return;
    }

    context.read<ManageEvmNetworksBloc>().add(
      EnableConfirmationAnswered(network, isConfirmed: isConfirmed == true),
    );
  }

  Future<void> _confirmBorrowedTicker(EvmNetwork network) async {
    final isConfirmed = await showPopUp<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;

        return AlertWithTwoActions(
          alertTitle: S.of(dialogContext).warning,
          alertContent: S
              .of(dialogContext)
              .added_network_borrowed_ticker_warning(network.name, network.symbol),
          leftButtonText: S.of(dialogContext).cancel,
          rightButtonText: S.of(dialogContext).continue_text,
          alertLeftActionButtonKey: const ValueKey(
            "manage_evm_networks_borrowed_ticker_cancel_button_key",
          ),
          alertRightActionButtonKey: const ValueKey(
            "manage_evm_networks_borrowed_ticker_continue_button_key",
          ),
          leftAlertButtonStyle: AlertButtonStyle(
            backgroundColor: colors.primary,
            textColor: colors.onPrimary,
            fontWeight: FontWeight.w500,
          ),
          rightAlertButtonStyle: AlertButtonStyle.secondary(dialogContext),
          actionLeftButton: () => Navigator.of(dialogContext).pop(false),
          actionRightButton: () => Navigator.of(dialogContext).pop(true),
        );
      },
    );

    if (!mounted) {
      return;
    }

    // Dismissing the popup any other way counts as Cancel
    context.read<ManageEvmNetworksBloc>().add(
      BorrowedTickerConfirmationAnswered(network, isConfirmed: isConfirmed == true),
    );
  }

  void _showRefusal(String message) {
    unawaited(
      showPopUp<void>(
        context: context,
        builder: (dialogContext) => AlertWithOneAction(
          alertTitle: S.of(dialogContext).warning,
          alertContent: message,
          buttonText: S.of(dialogContext).ok,
          buttonKey: const ValueKey("manage_evm_networks_refusal_ok_button_key"),
          buttonAction: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.state});

  final ManageEvmNetworksState state;

  @override
  Widget build(BuildContext context) {
    final chainListStatus = state.chainListStatus;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        spacing: 4,
        children: [
          const CakeImageWidget(
            imageUrl: "assets/new-ui/evm_network.svg",
            width: 75,
            height: 62.337,
          ),
          const AboutEvmNetworksLink(),
          if (chainListStatus is ChainListSavedCopy)
            Text(
              S
                  .of(context)
                  .chainlist_update_failed_saved_copy(
                    DateFormat.yMMMd(
                      Localizations.localeOf(context).toString(),
                    ).format(chainListStatus.date),
                  ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _NetworkList extends StatelessWidget {
  const _NetworkList({required this.state, required this.onEdit, required this.onToggle});

  final ManageEvmNetworksState state;
  final ValueChanged<EvmNetwork> onEdit;
  final void Function(EvmNetwork network, {required bool shouldEnable}) onToggle;

  // Leaves room for the search bar floating over the end of the list
  static const _floatingSearchClearance = 96.0;

  @override
  Widget build(BuildContext context) {
    final allNetworks = state.matchingSearch(state.allNetworks);

    return CustomScrollView(
      key: const ValueKey("manage_evm_networks_scrollable_key"),
      controller: ModalScrollController.of(context),
      slivers: [
        SliverToBoxAdapter(
          child: _ListHeader(
            state: state,
            popularRows: state
                .matchingSearch(state.popularNetworks)
                .map((network) => _networkRow(context, network))
                .toList(),
            manualRows: state
                .matchingSearch(state.manualNetworks)
                .map((network) => _networkRow(context, network))
                .toList(),
            hasAllNetworkRows: allNetworks.isNotEmpty,
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          sliver: SliverList.builder(
            itemCount: allNetworks.length,
            itemBuilder: (context, index) {
              final row = _networkRow(context, allNetworks[index]);

              return ListItemRegularRowWidget(
                key: ValueKey(row.keyValue),
                keyValue: row.keyValue,
                label: row.label,
                leadingWidget: row.leadingWidget,
                showArrow: false,
                trailingWidget: row.trailingWidget,
                isDense: true,
                isFirstInSection: index == 0,
                isLastInSection: index == allNetworks.length - 1,
              );
            },
          ),
        ),
        SliverToBoxAdapter(child: _ListFooter(state: state)),
        // The search bar rides above the keyboard, so the list makes room for both
        SliverToBoxAdapter(
          child: SizedBox(
            height: _floatingSearchClearance + MediaQuery.viewInsetsOf(context).bottom,
          ),
        ),
      ],
    );
  }

  ListItemRegularRow _networkRow(BuildContext context, EvmNetwork network) {
    final isToggling = state.togglingChainIds.contains(network.chainId);

    return ListItemRegularRow(
      keyValue: "manage_evm_networks_${network.chainId}_row_key",
      label: network.name,
      leadingWidget: CakeImageWidget(
        imageUrl: network.iconUrl,
        width: 24,
        height: 24,
        isRoundedSquare: true,
        isOutlined: true,
        fallbackName: network.name,
      ),
      showArrow: false,
      trailingWidget: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MoreButton(
            key: ValueKey(("manage_evm_networks_edit_button", network.chainId)),
            networkName: network.name,
            onPressed: isToggling ? null : () => onEdit(network),
          ),
          _EnableToggle(
            key: ValueKey(("manage_evm_networks_toggle", network.chainId)),
            network: network,
            isToggling: isToggling,
            onToggle: onToggle,
          ),
        ],
      ),
    );
  }
}

class _ListHeader extends StatelessWidget {
  const _ListHeader({
    required this.state,
    required this.popularRows,
    required this.manualRows,
    required this.hasAllNetworkRows,
  });

  final ManageEvmNetworksState state;
  final List<ListItemRegularRow> popularRows;
  final List<ListItemRegularRow> manualRows;
  final bool hasAllNetworkRows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Hero(state: state),
      const SizedBox(height: 24),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 24,
          children: [
            if (state.hasNoMatch)
              Text(
                S.of(context).no_networks_found,
                key: const ValueKey("manage_evm_networks_no_networks_found_text_key"),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            if (popularRows.isNotEmpty)
              _Section(title: S.of(context).picker_section_popular, rows: popularRows),
            if (manualRows.isNotEmpty)
              _Section(title: S.of(context).manually_added, rows: manualRows),
            if (hasAllNetworkRows)
              const Padding(padding: EdgeInsets.only(bottom: 12), child: _AllNetworksHeader()),
          ],
        ),
      ),
    ],
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows});

  final String title;
  final List<ListItemRegularRow> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          title,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            letterSpacing: -0.06,
          ),
        ),
      ),
      NewListSections(isDense: true, sections: {title: rows}),
    ],
  );
}

class _AllNetworksHeader extends StatelessWidget {
  const _AllNetworksHeader();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.bodySmall?.copyWith(letterSpacing: -0.06);

    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  S.of(context).all_networks,
                  style: textStyle?.copyWith(color: colors.onSurface),
                ),
                Text(
                  S.of(context).data_fetched_from_chainlist,
                  style: textStyle?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey("manage_evm_networks_chainlist_info_button_key"),
            tooltip: S.of(context).about_chainlist,
            onPressed: () => ChainListInfoSheet.show(context),
            icon: CakeImageWidget(
              imageUrl: "assets/new-ui/info.svg",
              width: 24,
              height: 24,
              colorFilter: ColorFilter.mode(colors.primary, BlendMode.srcIn),
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingSearch extends StatelessWidget {
  const _FloatingSearch({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final fadeColor = Theme.of(context).colorScheme.surfaceDim;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fadeColor.withValues(alpha: 0), fadeColor],
        ),
      ),
      padding: EdgeInsets.fromLTRB(17, 40, 17, 16 + MediaQuery.viewInsetsOf(context).bottom),
      // The field shows its clear button from the text, so it rebuilds as the text changes
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, _, _) => CurrencyPickerSearchField(
          key: const ValueKey("manage_evm_networks_search_field_key"),
          controller: controller,
          hintText: S.of(context).search,
          isFloating: true,
          padding: EdgeInsets.zero,
        ),
      ),
    );
  }
}

class _ListFooter extends StatelessWidget {
  const _ListFooter({required this.state});

  final ManageEvmNetworksState state;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.chainListStatus is ChainListFetching && state.allNetworks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (state.chainListStatus is ChainListFetchFailed) ...[
            const SizedBox(height: 24),
            Text(
              S.of(context).chainlist_fetch_failed,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            NewPrimaryButton(
              key: const ValueKey("manage_evm_networks_try_again_button_key"),
              onPressed: () =>
                  context.read<ManageEvmNetworksBloc>().add(const ChainListRetryRequested()),
              text: S.of(context).try_again,
              color: colors.surfaceContainer,
              textColor: colors.primary,
              labelStyle: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.07),
            ),
          ],
        ],
      ),
    );
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.networkName, required this.onPressed, super.key});

  final String networkName;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: "${S.of(context).edit} $networkName",
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onPressed,
      child: Container(
        width: 48,
        height: 48,
        padding: const EdgeInsets.only(left: 12, right: 12),
        alignment: Alignment.center,
        child: CakeImageWidget(
          imageUrl: "assets/new-ui/3dots_vertical.svg",
          width: 4,
          height: 15,
          colorFilter: ColorFilter.mode(
            Theme.of(context).colorScheme.onSurfaceVariant,
            BlendMode.srcIn,
          ),
        ),
      ),
    ),
  );
}

class _EnableToggle extends StatelessWidget {
  const _EnableToggle({
    required this.network,
    required this.isToggling,
    required this.onToggle,
    super.key,
  });

  final EvmNetwork network;
  final bool isToggling;
  final void Function(EvmNetwork network, {required bool shouldEnable}) onToggle;

  @override
  Widget build(BuildContext context) {
    if (isToggling) {
      return const SizedBox(
        width: 40,
        height: 24,
        child: Center(
          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }

    return Semantics(
      label: network.name,
      child: StandardSwitch(
        isCompact: true,
        value: network.isEnabled,
        onTapped: () => onToggle(network, shouldEnable: !network.isEnabled),
      ),
    );
  }
}
