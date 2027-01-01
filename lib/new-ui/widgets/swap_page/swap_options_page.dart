import "package:cake_wallet/di.dart";
import 'package:cake_wallet/entities/confidential_mode.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_selector.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart';
import 'package:cw_core/coin_control/coin_control_wallet.dart';
import 'package:cw_core/coin_control/coin_selection.dart';
import 'package:cw_core/unspent_coin_type.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/pages/coin_control_page.dart';
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/fiat_currency_picker_sheet.dart";
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/new-ui/widgets/swap_page/provider_options_page.dart';
import 'package:cake_wallet/new-ui/widgets/swap_page/refund_address_modal.dart';
import "package:cake_wallet/src/screens/exchange/widgets/currency_picker.dart";
import 'package:cake_wallet/src/widgets/new_list_row/new_list_section.dart';
import 'package:cake_wallet/src/widgets/picker.dart';
import "package:cake_wallet/utils/exchange_provider_logger.dart";
import "package:cake_wallet/utils/share_util.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import "package:flutter_bloc/flutter_bloc.dart";
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';

class SwapOptionsPage extends StatelessWidget {
  const SwapOptionsPage({required this.bloc, super.key});

  final SwapBloc bloc;


  @override
  Widget build(BuildContext context) => BlocBuilder<SwapBloc, SwapState>(
    bloc: bloc,
  builder: (context, state) => Column(
      children: [
        ModalTopBar(
          testId: "swap_options_page_top_bar",
          title: S.of(context).configure,
          leadingIcon: const Icon(Icons.arrow_back_ios_new),
          leadingSemanticLabel: S.of(context).seed_alert_back,
          onLeadingPressed: Navigator.of(context).pop,
        ),
        Expanded(
          child: SingleChildScrollView(
          controller: ModalScrollController.of(context),
          child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0) +
              MediaQuery.paddingOf(context).copyWith(top: 0),
          child: Column(
            spacing: 24,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.of(context).current_swap,
                    style: TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurface),
                  ),
                  if(state is SwapStateWithInputs)
                  Text(
                    "${state.depositAmount.currency.title} → ${state.payoutAmount.currency.title}",
                    style: TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.primary),
                  )
                ],
              ),
              if(state is SwapStateWithInputs)
              NewListSections(
                  showHeader: true,
                  getCheckboxValue: (key) => state.isFixedRate,
                  updateCheckboxValue: (key, val) {},
                  sections: {
                    "": [
                      ListItemToggle(
                          keyValue: "fixed rate",
                          label: S.of(context).fixed_rate,
                          value: state.isFixedRate,
                          onChanged: (val) {
                            bloc.add(FixedRateToggled());
                          }),
                      if (state is SwapInputState)
                        ListItemToggle(
                            keyValue: "decentralized only",
                            label: S.of(context).decentralized_only,
                            value: state.forceDecentralizedProviders,
                            onChanged: (val) {
                              bloc.add(ForceDecentralizedExchangesToggled());
                            }),
                      if (state is SwapInputState && _selectableModes(state).length > 1)
                        ListItemSelector(
                            keyValue: "confidential_mode",
                            label: S.of(context).confidentiality,
                            options: [_modeLabel(state.confidentialMode)],
                            onTap: () => _showModePicker(context, state)),
                      ListItemRegularRow(
                          keyValue: "refund",
                          label: S.of(context).set_refund_address,
                          onTap: () {
                            showModalBottomSheet(
                                isScrollControlled: true,
                                context: context,
                                builder: (context) => RefundAddressModal(
                                      selectedCurrency: state.depositAmount.currency)).then((val) {
                              if (val != null && val is String) {
                                bloc.add(SourceChanged(state.source.withAddress(val)));
                              }
                            });
                          })
                    ],
                    S.of(context).general: [
                      ListItemRegularRow(
                          keyValue: "providers",
                          label: S.of(context).swap_providers,
                          onTap: () {
                            Navigator.of(context).push(CupertinoPageRoute(
                                builder: (context) => Material(
                                    child: ProviderOptionsPage(
                                        bloc: bloc))));
                          }),
                      if (bloc.wallet is CoinControlWallet && !state.isExternalSend)
                        ListItemRegularRow(
                            keyValue: "coin control",
                            label: "Coin Control",
                            onTap: () async {
                              final page = getIt.get<NewCoinControlPage>(
                                param1: CoinControlPageArgs(
                                  canEdit: true,
                                  coinTypeToSpendFrom: UnspentCoinType.nonMweb,
                                  initialSelection: state is SwapInputState
                                      ? state.coinSelection
                                      : null,
                                ),
                              );
                              final selection =
                                  await showCupertinoModalBottomSheet<CoinSelection?>(
                                      enableDrag: false,
                                      useRootNavigator: true,
                                      isDismissible: false,
                                      context: context,
                                      builder: (_) => page
                                  );
                              if (selection != null) {
                                bloc.add(CoinSelectionChanged(selection));
                              }
                            }),
                      ListItemSelector(
                          keyValue: "curr",
                          label: S.of(context).change_fiat_currency,
                          options: [bloc.fiat.label],
                          onTap: () {
                            FiatCurrencyPickerSheet.show(
                              context: context,
                              selected: bloc.fiat,
                              onSelected: (curr) {
                                bloc.add(FiatCurrencyChanged(curr));
                              },
                            );

                          })
                    ],
                  })
            ],
          ),
          ),
          ),
        )
      ],
    ),
);

  /// The modes that an available provider supports. The current one is always included, so that
  /// a saved mode can be changed back when its provider is gone.
  List<ConfidentialMode> _selectableModes(SwapInputState state) => ConfidentialMode.values
      .where(
        (mode) =>
            mode == ConfidentialMode.standard ||
            mode == state.confidentialMode ||
            state.availableProviders
                .any((provider) => bloc.rateCubit.supportsConfidentialMode(provider, mode)),
      )
      .toList();

  Future<void> _showModePicker(BuildContext context, SwapInputState state) {
    final modes = _selectableModes(state);
    return showPopUp<void>(
      context: context,
      builder: (_) => Picker<ConfidentialMode>(
        items: modes,
        selectedAtIndex: modes.indexOf(state.confidentialMode),
        onItemSelected: (mode) => bloc.add(ConfidentialModeChanged(mode)),
        displayItem: _modeLabel,
        isSeparated: false,
      ),
    );
  }

  String _modeLabel(ConfidentialMode mode) => switch (mode) {
    ConfidentialMode.standard => S.current.standard,
    ConfidentialMode.private => S.current.confidentiality_private,
    ConfidentialMode.zk => "ZK",
  };
}
