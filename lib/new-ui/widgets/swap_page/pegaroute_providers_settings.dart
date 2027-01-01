import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_route_settings.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/settings/pegaroute_providers_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";

class PegarouteProvidersSettings extends StatelessWidget {
  const PegarouteProvidersSettings({
    super.key,
    required this.pegarouteProvidersViewModel,
    this.providerLabels = pegarouteProviderLabels,
  });

  final PegarouteProvidersViewModel pegarouteProvidersViewModel;
  final Map<String, String> providerLabels;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      spacing: 24,
      children: [
        ModalTopBar(
          testId: "pegaroute_providers_settings_top_bar",
          title: "Pegaroute ${S.of(context).providers}",
          leadingIcon: const Icon(Icons.arrow_back_ios_new),
          leadingSemanticLabel: S.of(context).seed_alert_back,
          onLeadingPressed: Navigator.of(context).pop,
        ),
        Expanded(
          child: SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18.0),
                child: Observer(
                  builder: (_) => Column(
                    spacing: 12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(),
                      Text(S.of(context).providers),
                      NewListSections(
                        getCheckboxValue: (key) =>
                            pegarouteProvidersViewModel.providerStates[key] ?? true,
                        updateCheckboxValue: (key, val) {},
                        sections: {
                          "": [
                            for (final entry in providerLabels.entries)
                              ListItemToggle(
                                keyValue: entry.key,
                                label: entry.value,
                                value:
                                    pegarouteProvidersViewModel.providerStates[entry.key] ?? true,
                                onChanged: (val) =>
                                    pegarouteProvidersViewModel.toggleProviderState(entry.key),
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
      ],
    ),
  );
}
