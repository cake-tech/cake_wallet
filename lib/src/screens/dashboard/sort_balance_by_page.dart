import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/entities/sort_balance_types.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/dashboard/home_settings_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";

class SortBalanceByPage extends StatelessWidget {
  const SortBalanceByPage(this._homeSettingsViewModel, {super.key});

  final HomeSettingsViewModel _homeSettingsViewModel;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: SafeArea(
          child: Column(
            children: [
              ModalTopBar(
                testId: "sort_balance_by_page_top_bar",
                title: S.of(context).sort_by,
                leadingIcon: const Icon(Icons.arrow_back_ios_new),
                leadingSemanticLabel: S.of(context).seed_alert_back,
                onLeadingPressed: Navigator.of(context).pop,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Observer(
                    builder: (_) => NewListSections(
                      sections: {
                        "": [
                          for (final sortBalanceBy in SortBalanceBy.values)
                            ListItemRegularRow(
                              keyValue: sortBalanceBy.name,
                              label: sortBalanceBy.toString(),
                              showArrow: false,
                              trailingWidget: Semantics(
                                button: true,
                                selected: sortBalanceBy == _homeSettingsViewModel.sortBalanceBy,
                                inMutuallyExclusiveGroup: true,
                                child: SizedBox.square(
                                  dimension: 24,
                                  child: sortBalanceBy == _homeSettingsViewModel.sortBalanceBy
                                      ? Icon(
                                          Icons.check,
                                          size: 20,
                                          color: Theme.of(context).colorScheme.primary,
                                        )
                                      : null,
                                ),
                              ),
                              onTap: () {
                                _homeSettingsViewModel.setSortBalanceBy(sortBalanceBy);
                                Navigator.of(context).pop();
                              },
                            ),
                        ],
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
