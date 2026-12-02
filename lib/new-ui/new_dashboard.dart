import 'dart:io';

import "package:cake_wallet/ci_build_overlay.dart";
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/preferences_key.dart';
import "package:cake_wallet/new-ui/modal_transition_snapshot.dart";
import "package:cake_wallet/new-ui/page_open_listener.dart";
import "package:cake_wallet/new-ui/page_open_listener.dart";
import 'package:cake_wallet/new-ui/pages/charts_page.dart';
import 'package:cake_wallet/new-ui/pages/home_page.dart';
import 'package:cake_wallet/new-ui/widgets/changelog_modal.dart';
import "package:cake_wallet/new-ui/widgets/more_actions_button.dart";
import "package:cake_wallet/new-ui/widgets/wallet_removal_popup.dart";
import 'package:cake_wallet/new-ui/pages/address_book/contact_list_page.dart';
import 'package:cake_wallet/src/screens/dashboard/pages/cake_features_page.dart';
import 'package:cake_wallet/src/screens/dashboard/widgets/new_main_navbar_widget.dart';
import 'package:cake_wallet/src/screens/wallet_connect/services/bottom_sheet_service.dart';
import 'package:cake_wallet/src/screens/wallet_connect/widgets/bottom_sheet/bottom_sheet_listener_widget.dart';
import 'package:cake_wallet/src/screens/wallet_list/wallet_list_page.dart';
import 'package:cake_wallet/src/widgets/vulnerable_seeds_popup.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/utils/version_comparator.dart';
import 'package:flutter/material.dart';
import 'package:mobx/mobx.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../view_model/dashboard/dashboard_view_model.dart';

class NewDashboard extends StatefulWidget {
  NewDashboard({
    super.key,
    required this.dashboardViewModel,
    required this.bottomSheetService,
  });

  final DashboardViewModel dashboardViewModel;
  final BottomSheetService bottomSheetService;

  final List<Widget> dashboardPageWidgets = [
    getIt.get<NewHomePage>(),
    getIt.get<WalletListPage>(),
    // getIt.get<ContactListPage>(),
    getIt.get<CakeFeaturesPage>(),
    getIt.get<ChartsPage>()
  ];

  @override
  State<NewDashboard> createState() => _NewDashboardState();
}

class _NewDashboardState extends State<NewDashboard> {
  int _selectedPage = 0;

  @override
  void initState() {
    super.initState();
    reaction((_) => widget.dashboardViewModel.appStore.wallet, (_) {
      setState(() {
        _selectedPage = 0;
      });
      _showWalletRemovalPopup(context);
    });

    Future.delayed(Duration(milliseconds: 300)).then((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showChangelog(context);
      });
    });
    _showVulnerableSeedsPopup(context);
    _showWalletRemovalPopup(context);
  }

  @override
  Widget build(BuildContext context) {
    return BottomSheetListener(
      bottomSheetService: widget.bottomSheetService,
      child: CupertinoScaffold(
        body: ModalTransitionSnapshot(
          child: Material(
            key: ValueKey("new_dashboard_page_key"),
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                // widget.dashboardPageWidgets[_selectedPage],
                IndexedStack(
                  index: _selectedPage,
                  children: [
                    for (int i = 0; i < widget.dashboardPageWidgets.length; i++)
                      TickerMode(enabled: i == _selectedPage, child: widget.dashboardPageWidgets[i]),
                  ],
                ),
                IgnorePointer(
                  child: Container(
                    height: 150,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Theme.of(context).colorScheme.surfaceDim.withAlpha(5),
                          Theme.of(context).colorScheme.surfaceDim.withAlpha(50),
                          Theme.of(context).colorScheme.surfaceDim.withAlpha(100),
                          Theme.of(context).colorScheme.surfaceDim.withAlpha(150),
                          Theme.of(context).colorScheme.surfaceDim.withAlpha(200),
                          Theme.of(context).colorScheme.surfaceDim.withAlpha(200),
                        ],
                      ),
                    ),
                  ),
                ),
                // Invisible pointer-absorbing strip behind the nav bar: it must not
                // be reachable by screen-reader traversal either.
                ExcludeSemantics(
                  child: SafeArea(
                    bottom: !(Platform.isIOS),
                    child: SizedBox(
                      width: double.infinity,
                      height: NewMainNavBar.barHeight + NewMainNavBar.barBottomPadding,
                      child: AbsorbPointer(
                        absorbing: true,
                        child: Container(color: Colors.transparent),
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    top: false,
                    bottom: !(Platform.isIOS),
                    child: Padding(
                      padding: EdgeInsets.only(bottom: NewMainNavBar.barBottomPadding),
                      child: Row(
                        spacing:12,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: NewMainNavBar(
                              dashboardViewModel: widget.dashboardViewModel,
                              selectedIndex: _selectedPage,
                              onItemTap: (index) {
                                setState(() {
                                  _selectedPage = index;
                                });
                                if (widget.dashboardPageWidgets[_selectedPage] case PageOpenListener page) {
                                  page.onPageOpen();
                                }
                              },
                            ),
                          ),
                          MoreActionsButton(
                            key: const ValueKey("dashboard_page_more_actions_button_key"),
                            dashboardViewModel: widget.dashboardViewModel,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showChangelog(BuildContext context) async {
    if(CiBuildOverlay.isCiBuild) {
      return;
    }

    final sharedPrefs = await SharedPreferences.getInstance();
    final currentAppVersion = VersionComparator.getExtendedVersionNumber(
        widget.dashboardViewModel.settingsStore.appVersion);
    final lastSeenAppVersion = sharedPrefs.getInt(PreferencesKey.lastSeenAppVersion);
    final isNewInstall = sharedPrefs.getBool(PreferencesKey.isNewInstall) ?? true;

    if (currentAppVersion != lastSeenAppVersion && !isNewInstall) {
      Future<void>.delayed(
        Duration(seconds: 1),
        () {
          if (context.mounted) {
            showModalBottomSheet(
                isScrollControlled: true,
                context: context,
                builder: (context) {
                  return ChangelogModal(
                    version: widget.dashboardViewModel.settingsStore.appVersion,
                    languageCode: widget.dashboardViewModel.settingsStore.languageCode,
                  );
                });
          }
        },
      );

      sharedPrefs.setInt(PreferencesKey.lastSeenAppVersion, currentAppVersion);
    } else if (isNewInstall) {
      sharedPrefs.setInt(PreferencesKey.lastSeenAppVersion, currentAppVersion);
    }
  }

  void _showVulnerableSeedsPopup(BuildContext context) async {
    final List<String> affectedWalletNames = await widget.dashboardViewModel.checkAffectedWallets();

    if (affectedWalletNames.isNotEmpty) {
      Future<void>.delayed(
        Duration(seconds: 1),
        () {
          if (context.mounted) {
            showPopUp<void>(
              context: context,
              builder: (BuildContext context) {
                return VulnerableSeedsPopup(affectedWalletNames);
              },
            );
          }
        },
      );
    }
  }

  Future<void> _showWalletRemovalPopup(BuildContext context) async {
    if(await widget.dashboardViewModel.shouldShowRemovalPopup()) {
      await Future.delayed(const Duration(seconds: 1));
      final toBeRemoved = await widget.dashboardViewModel.walletsToBeRemoved;
      if(context.mounted) {
        await showPopUp<void>(context: context, builder: (context)=>WalletRemovalPopup(affectedWallets: toBeRemoved,));
      }
    }
  }
}
