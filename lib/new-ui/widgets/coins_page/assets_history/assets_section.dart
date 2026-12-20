import "package:cake_wallet/generated/i18n.dart";
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/asset_details_modal.dart';
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/assets_history_action_row.dart";
import "package:cake_wallet/routes.dart";
import 'package:cake_wallet/view_model/dashboard/dashboard_view_model.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

import 'asset_tile.dart';

class AssetsSection extends StatelessWidget {
  const AssetsSection({super.key, required this.dashboardViewModel});

  final DashboardViewModel dashboardViewModel;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 64.0),
        child: Observer(builder: (context) {
          final hasMweb = dashboardViewModel.hasMweb && dashboardViewModel.mwebEnabled;
          final hasManageAssets = dashboardViewModel.balanceViewModel.isHomeScreenSettingsEnabled;
          final assetCount =
              dashboardViewModel.balanceViewModel.formattedBalances.length + (hasMweb ? 1 : 0);
          return ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.only(top: 12, bottom: 18),
            physics: NeverScrollableScrollPhysics(),
            itemCount: assetCount + (hasManageAssets ? 1 : 0),
            separatorBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18.0),
              child: Container(
                color: Theme.of(context).colorScheme.surfaceContainer,
                height: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  child: Container(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  ),
                ),
              ),
            ),
            itemBuilder: (context, index) {
              if (index == assetCount) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: AssetsHistoryActionRow(
                    title: S.of(context).manage_assets,
                    onPressed: () => Navigator.of(context).pushNamed(
                      Routes.homeSettings,
                      arguments: dashboardViewModel.balanceViewModel,
                    ),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(18)),
                    ),
                  ),
                );
              }

              return Observer(builder: (context) {
                if (hasMweb) {
                  final balance = dashboardViewModel.balanceViewModel.formattedBalances.first;
                  return AssetTile(
                    showSwap: dashboardViewModel.isEnabledSwapAction,
                    balance: balance,
                    fiatBalance: index > 0
                        ? balance.fiatSecondAvailableBalance
                        : balance.fiatAvailableBalance,
                    showSecondary: index > 0 ? true : false,
                    wallet: dashboardViewModel.wallet,
                    chainIconPath:
                        index > 0 ? dashboardViewModel.wallet.currency.chainIconPath! : "",
                    trailingText: index > 0 ? "MWEB" : null,
                    modalMode: index > 0
                        ? AssetDetailsModalModes.ltcPrivate
                        : AssetDetailsModalModes.ltcTransparent,
                    isFirst: index == 0,
                    isLast: index != 0,
                    title: index > 0 ? "Litecoin Private" : null,
                  );
                }

                final balance =
                    dashboardViewModel.balanceViewModel.formattedBalances.elementAt(index);
                return AssetTile(
                  showSwap: dashboardViewModel.isEnabledSwapAction,
                  showBridgeButton: dashboardViewModel.showBridge(balance.asset),
                  balance: balance,
                  fiatBalance: balance.fiatAvailableBalance,
                  wallet: dashboardViewModel.wallet,
                  isFirst: index == 0,
                  isLast: !hasManageAssets && index == assetCount - 1,
                  chainIconPath: _getChainIconPath(),
                );
              });
            },
          );
        }),
      ),
    );
  }

  // TODO refactor chainIconPath to get rid of this ugly thing. it's needed because arbitrum's wallet currency isn't arb
  String _getChainIconPath() {
    try {
      return CryptoCurrency.fromString(
              dashboardViewModel.wallet.currency.tag ?? dashboardViewModel.wallet.currency.title)
          .chainIconPath!;
    } catch (e) {
      return dashboardViewModel.wallet.currency.chainIconPath ?? "";
    }
  }
}
