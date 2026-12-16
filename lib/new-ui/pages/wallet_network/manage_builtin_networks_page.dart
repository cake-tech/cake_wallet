import "dart:async";

import "package:bloc_presentation/bloc_presentation.dart";
import "package:cake_wallet/core/wallet_network.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/wallet_network/network_page_scaffold.dart";
import "package:cake_wallet/new-ui/viewmodels/wallet_network/manage_builtin_networks_cubit.dart";
import "package:cake_wallet/new-ui/widgets/wallet_network/hide_networks_dialog.dart";
import "package:cake_wallet/src/widgets/alert_with_one_action.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class ManageBuiltinNetworksPage extends StatelessWidget {
  const ManageBuiltinNetworksPage({required this.cubit, super.key});

  final ManageBuiltinNetworksCubit cubit;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return BlocProvider<ManageBuiltinNetworksCubit>(
      create: (_) => cubit,
      child: NetworkPageScaffold(
        title: S.of(context).show_networks,
        body:
            BlocPresentationListener<ManageBuiltinNetworksCubit, ManageBuiltinNetworksPresentation>(
              listener: (context, event) => switch (event) {
                LastVisibleNetworkHideRefused() => showPopUp<void>(
                  context: context,
                  builder: (dialogContext) => AlertWithOneAction(
                    alertTitle: S.of(dialogContext).warning,
                    alertContent: S.of(dialogContext).at_least_one_network_visible,
                    buttonText: S.of(dialogContext).ok,
                    buttonKey: const ValueKey("manage_builtin_networks_refusal_ok_button_key"),
                    buttonAction: () => Navigator.of(dialogContext).pop(),
                  ),
                ),
              },
              child: BlocBuilder<ManageBuiltinNetworksCubit, ManageBuiltinNetworksState>(
                builder: (context, state) => PopScope<Object?>(
                  canPop: context.read<ManageBuiltinNetworksCubit>().networksToHide.isEmpty,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) {
                      unawaited(_confirmHiding(context));
                    }
                  },
                  child: SingleChildScrollView(
                    key: const ValueKey("manage_builtin_networks_scrollable_key"),
                    controller: ModalScrollController.of(context),
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                    child: Column(
                      children: [
                        Text(
                          S.of(context).manage_builtin_networks_description,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            letterSpacing: -0.06,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          S.of(context).show_networks_existing_wallets_note,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.primary,
                            letterSpacing: -0.06,
                          ),
                        ),
                        const SizedBox(height: 24),
                        NewListSections(
                          isDense: true,
                          sections: {
                            "": [
                              for (final type in state.networks)
                                ListItemToggle(
                                  keyValue: "manage_builtin_networks_${type.name}_row_key",
                                  label: walletTypeToDisplayName(type),
                                  iconPath: builtinNetworkIconPath(type),
                                  value: state.isVisible(type),
                                  onChanged: (_) => context
                                      .read<ManageBuiltinNetworksCubit>()
                                      .toggleVisibility(type),
                                ),
                            ],
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ),
    );
  }

  Future<void> _confirmHiding(BuildContext context) async {
    final cubit = context.read<ManageBuiltinNetworksCubit>();
    final isConfirmed = await showPopUp<bool>(
      context: context,
      builder: (_) => HideNetworksDialog(networks: cubit.networksToHide),
    );

    if (isConfirmed != true || !context.mounted) {
      return;
    }

    cubit.confirmHiding();
    Navigator.of(context).pop();
  }
}
