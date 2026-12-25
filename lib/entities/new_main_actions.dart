import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:flutter/material.dart";

class NewMainActions {

  NewMainActions._({
    required this.key,
    required this.name,
    required this.image,
    this.animatedImage,
    required this.onTap,
    this.isEnabled,
    this.canShow,
  });
  final Key key;
  final String Function(BuildContext context) name;
  final String image;
  final String? animatedImage;
  final VoidCallback onTap;
  final bool Function(DashboardViewModel viewModel)? isEnabled;
  final bool Function(DashboardViewModel viewModel)? canShow;

  static List<NewMainActions> all = [
    homeAction,
    walletsAction,
    // contactsAction,
    appsAction,
    chartsAction,
  ];

  static NewMainActions homeAction = NewMainActions._(
    name: (context) => S.of(context).home,
    image: "assets/new-ui/navbar/home.svg",
    animatedImage: "assets/new-ui/navbar/home.json",
    key: const ValueKey("dashboard_page_home_action_button_key"),
    onTap: () {},
  );

  static NewMainActions walletsAction = NewMainActions._(
    name: (context) => S.of(context).wallets,
    image: "assets/new-ui/navbar/wallets.svg",
    animatedImage: "assets/new-ui/navbar/wallet.json",
    key: const ValueKey("dashboard_page_wallets_action_button_key"),
    onTap: () {},
  );

  // static NewMainActions contactsAction = NewMainActions._(
  //   name: (context) => S.of(context).contacts,
  //   image: "assets/new-ui/navbar/contacts.svg",
  //   key: const ValueKey("dashboard_page_contacts_action_button_key"),
  //   onTap: () {},
  // );

  static NewMainActions appsAction = NewMainActions._(
    name: (context) => S.of(context).apps,
    image: "assets/new-ui/navbar/apps.svg",
    animatedImage: "assets/new-ui/navbar/apps.json",
    key: const ValueKey("dashboard_page_apps_action_button_key"),
    canShow: (dashboardVM) => dashboardVM.showApps,
    onTap: () {},
  );

  static NewMainActions chartsAction = NewMainActions._(
    name: (context) => S.of(context).charts,
    image: "assets/new-ui/navbar/charts.svg",
    animatedImage: "assets/new-ui/navbar/charts.json",
    key: const ValueKey("dashboard_page_charts_action_button_key"),
    canShow: (dashboardVM) => dashboardVM.showCharts,
    onTap: () {},
  );
}
