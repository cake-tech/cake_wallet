import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/assets_history_section.dart';
import "package:cake_wallet/new-ui/widgets/pill_segmented_control.dart";
import 'package:cake_wallet/view_model/dashboard/dashboard_view_model.dart';
import 'package:flutter/material.dart';

class AssetsTopBar extends StatelessWidget {
  const AssetsTopBar({
    super.key,
    required this.onTabChange,
    required this.onTransactionHistoryOpened,
    required this.selectedTab,
    required this.tabs,
    required this.dashboardViewModel,
  });

  final void Function(int) onTabChange;
  final VoidCallback onTransactionHistoryOpened;
  final int selectedTab;
  final List<AssetsHistorySectionTab> tabs;
  final DashboardViewModel dashboardViewModel;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 20, left: 18, right: 18),
          child: PillSegmentedControl<AssetsHistorySectionTab>.tabs(
            items: tabs,
            selectedItem: tabs[selectedTab],
            labelFor: (tab) => tab.title,
            onSelected: (tab) => onTabChange(tabs.indexOf(tab)),
          ),
        ),
      );
}
