import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/assets_history_section.dart';
import 'package:cake_wallet/new-ui/widgets/line_tab_switcher.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import "package:cake_wallet/themes/core/rounded_shapes.dart";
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
    required this.hideActionButton,
  });

  final void Function(int) onTabChange;
  final VoidCallback onTransactionHistoryOpened;
  final int selectedTab;
  final List<AssetsHistorySectionTab> tabs;
  final DashboardViewModel dashboardViewModel;
  final bool hideActionButton;

  @override
  Widget build(BuildContext context) {
    final actionButton = hideActionButton ? null : tabs[selectedTab].actionButton;

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(
          top: 20,
          bottom: 0,
          left: 12,
          right: 18,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            LineTabSwitcher(
              tabs: tabs.map((item) => item.title).toList(),
              onTabChange: onTabChange,
              selectedTab: selectedTab,
            ),
            AnimatedSwitcher(
              duration: Duration(milliseconds: 300),
              layoutBuilder: (currentChild, previousChildren) {
                return Stack(
                  alignment: Alignment.centerRight,
                  children: <Widget>[
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                );
              },
              child: Row(
                key: ValueKey(selectedTab),
                spacing: 8,
                children: [
                  // Built conditionally rather than rendered at opacity 0: an
                  // invisible chip stayed focusable for screen readers. The
                  // SizedBox keeps the 40px header height the invisible chip
                  // used to occupy.
                  if (actionButton == null)
                    const SizedBox(height: 40)
                  else
                    MergeSemantics(
                      child: Semantics(
                        identifier: "assets_history_action_button_key",
                        button: true,
                        child: GestureDetector(
                          key: const ValueKey("assets_history_action_button_key"),
                          onTap: actionButton.onPressed,
                          child: Container(
                            height: 40,
                            decoration: RoundedDecoration(
                              borderRadius: BorderRadius.circular(999999),
                              color: Theme.of(context).colorScheme.surfaceContainer,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12.0),
                              child: Row(
                                spacing: 6,
                                children: [
                                  if (actionButton.title.isNotEmpty)
                                    Text(
                                      actionButton.title,
                                      style:
                                          TextStyle(color: Theme.of(context).colorScheme.primary),
                                    ),
                                  ExcludeSemantics(
                                    child: CakeImageWidget(
                                        imageUrl: actionButton.iconPath,
                                        colorFilter: ColorFilter.mode(
                                            Theme.of(context).colorScheme.primary,
                                            BlendMode.srcIn)),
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
            ),
          ],
        ),
      ),
    );
  }
}
