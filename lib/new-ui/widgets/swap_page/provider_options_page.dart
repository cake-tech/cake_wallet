import 'package:cake_wallet/core/utilities.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/confidential_mode.dart';
import 'package:cake_wallet/entities/new_ui_entities/list_item/list_Item_checkbox.dart';
import 'package:cake_wallet/exchange/exchange_provider_description.dart';
import 'package:cake_wallet/exchange/provider/exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/pegaroute/pegaroute_route_settings.dart';
import 'package:cake_wallet/generated/i18n.dart';
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/new-ui/widgets/swap_page/pegaroute_providers_settings.dart';
import 'package:cake_wallet/new-ui/widgets/swap_page/trocador_providers_settings.dart';
import 'package:cake_wallet/src/widgets/alert_with_one_action.dart';
import 'package:cake_wallet/src/widgets/new_list_row/new_list_section.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/settings/pegaroute_providers_view_model.dart';
import 'package:cake_wallet/view_model/settings/trocador_providers_view_model.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import "package:flutter_bloc/flutter_bloc.dart";
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';

class ProviderOptionsPage extends StatelessWidget {
  const ProviderOptionsPage({super.key, required this.bloc});

  final SwapBloc bloc;

  @override
  Widget build(BuildContext context) => BlocBuilder<SwapBloc, SwapState>(
      bloc: bloc,
      builder: (context, state) {
        if(state case final SwapInputState s) {
          bool supportsMode(ExchangeProviderDescription provider) =>
              bloc.rateCubit.supportsConfidentialMode(provider, s.confidentialMode);
          final decentralizedProviders = s.availableProviders
              .where((provider) => !provider.isCentralized && supportsMode(provider))
              .toList();
          final centralizedProviders = s.availableProviders
              .where((provider) => provider.isCentralized && supportsMode(provider))
              .toList();
          final showDecentralized = s.confidentialMode == ConfidentialMode.standard ||
              decentralizedProviders.isNotEmpty;
          final showCentralized = s.confidentialMode == ConfidentialMode.standard ||
              centralizedProviders.isNotEmpty;
          return Column(
            children: [
              ModalTopBar(
                testId: "provider_options_page_top_bar",
                title: S.of(context).swap_providers,
                onLeadingPressed: Navigator.of(context).pop,
                leadingIcon: const Icon(Icons.arrow_back_ios_new),
              leadingSemanticLabel: S.of(context).seed_alert_back,),
              Expanded(
                child: SingleChildScrollView(
                  controller: ModalScrollController.of(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0) +
                        MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0),
                    child: Column(
                      children: [
                        if (showDecentralized || showCentralized)
                          SizedBox(height: 24),
                        if (showDecentralized)
                        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Text(
                            S.of(context).decentralized,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                          Row(
                            spacing: 20,
                            children: [
                              GestureDetector(
                                onTap: () {
                                  for (final provider in decentralizedProviders) {
                                    if(!s.enabledProviders.contains(provider))
                                      bloc.add(ProviderToggled(provider));
                                  }
                                },
                                child: Text(
                                  S.of(context).select_all,
                                  style: TextStyle(color: Theme.of(context).colorScheme.primary),
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  for (final provider in decentralizedProviders) {
                                    if(s.enabledProviders.contains(provider)) {
                                      bloc.add(ProviderToggled(provider));
                                    }
                                  }
                                },
                                child: Text(S.of(context).unselect_all,
                                    style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                              )
                            ],
                          )
                        ]),
                        if (showDecentralized)
                          SizedBox(height: 12),
                        if (showDecentralized)
                        NewListSections(
                            getCheckboxValue: (key) =>
                            s.enabledProviders
                                .firstWhereOrNull((e) => e.title == key) !=
                                null,
                            updateCheckboxValue: (key, val) {},
                            sections: {
                              S.of(context).decentralized: decentralizedProviders.map((item) {
                                final settingsPageBuilder = providerSettingsPageBuilder(item);
                                return ListItemCheckbox(
                                    iconPath: item.image,
                                    keyValue: item.title,
                                    label: item.title,
                                    showArrow: settingsPageBuilder != null,
                                    value: s.enabledProviders.contains(item),
                                    subtitle: settingsPageBuilder != null
                                        ? S.of(context).manage_providers
                                        : null,
                                    onTap: settingsPageBuilder != null
                                        ? () => _openSettingsPage(context, settingsPageBuilder)
                                        : null,
                                    onChanged: (val) {
                                      bloc.add(ProviderToggled(item));
                                    });
                              }).toList(),
                            }),
                        if (showDecentralized && showCentralized)
                          SizedBox(height: 24),
                        if (showCentralized)
                        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Text(S.of(context).centralized,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          Row(
                            spacing: 20,
                            children: [
                              GestureDetector(
                                onTap: () {
                                  for (final provider in centralizedProviders) {
                                    if(!s.enabledProviders.contains(provider))
                                      bloc.add(ProviderToggled(provider));
                                  }
                                },
                                child: Text(
                                  S.of(context).select_all,
                                  style: TextStyle(color: Theme.of(context).colorScheme.primary),
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  for (final provider in centralizedProviders) {
                                    if(s.enabledProviders.contains(provider))
                                    bloc.add(ProviderToggled(provider));
                                  }
                                },
                                child: Text(S.of(context).unselect_all,
                                    style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                              )
                            ],
                          )
                        ]),
                        if (showCentralized)
                          SizedBox(height: 12),
                        if (showCentralized)
                        Stack(
                          children: [
                            NewListSections(
                                getCheckboxValue: (key) =>
                                s.enabledProviders
                                    .firstWhereOrNull((e) => e.title == key) !=
                                    null,
                                updateCheckboxValue: (key, val) {},
                                sections: {
                                  S.of(context).centralized: centralizedProviders.map((item) {
                                    final settingsPageBuilder = providerSettingsPageBuilder(item);
                                    return ListItemCheckbox(
                                        iconPath: item.image,
                                        keyValue: item.title,
                                        label: item.title,
                                        showArrow: settingsPageBuilder != null,
                                        value: s.enabledProviders.contains(item),
                                        subtitle: settingsPageBuilder != null
                                            ? S.of(context).manage_providers
                                            : null,
                                        onTap: settingsPageBuilder != null
                                            ? () => _openSettingsPage(context, settingsPageBuilder)
                                            : null,
                                        onChanged: (val) {
                                          bloc.add(ProviderToggled(item));
                                        });
                                  }).toList(),
                                }),
                            if (s.forceDecentralizedProviders)
                              Positioned.fill(
                                  child: Container(
                                    decoration: BoxDecoration(
                                        color: Colors.black12.withAlpha(128),
                                        borderRadius: BorderRadius.circular(16)),
                                  ))
                          ],
                        ),
                        SizedBox(height: 36)
                      ],
                    ),
                  ),
                ),
              )
            ],
          );
        } return SizedBox.shrink();
      },
    );

  void _openSettingsPage(BuildContext context, WidgetBuilder builder) {
    // build the page once, a rebuild of the route must not create a new view model
    final page = builder(context);
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));
  }
}

/// Returns the settings page for providers that have one, or null otherwise.
WidgetBuilder? providerSettingsPageBuilder(ExchangeProviderDescription provider) => switch (provider) {
      ExchangeProviderDescription.trocador => (context) {
          final vm = getIt.get<TrocadorProvidersViewModel>();
          return Material(child: TrocadorProvidersSettings(trocadorProvidersViewModel: vm));
        },
      ExchangeProviderDescription.pegaroute => (context) {
          final vm = getIt.get<PegarouteProvidersViewModel>();
          return Material(child: PegarouteProvidersSettings(pegarouteProvidersViewModel: vm));
        },
      ExchangeProviderDescription.pegarouteCex => (context) {
          final vm = getIt.get<PegarouteProvidersViewModel>();
          return Material(
              child: PegarouteProvidersSettings(
                  pegarouteProvidersViewModel: vm,
                  providerLabels: pegarouteCexProviderLabels));
        },
      _ => null,
    };
