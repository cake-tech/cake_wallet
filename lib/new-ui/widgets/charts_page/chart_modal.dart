import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/main.dart";
import "package:cake_wallet/new-ui/modal_navigator.dart";
import "package:cake_wallet/new-ui/pages/buy_sell/buy_sell_amount_page.dart";
import "package:cake_wallet/new-ui/pages/swap_page.dart";
import "package:cake_wallet/new-ui/viewmodels/charts/charts_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/currency_provider.dart";
import "package:cake_wallet/new-ui/widgets/action_button.dart";
import "package:cake_wallet/new-ui/widgets/charts_page/chart_header.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/view_model/buy/buy_sell_view_model.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class ChartModal extends StatelessWidget {
  const ChartModal({required this.bloc, required this.currency, required this.isFavorite, super.key});

  final CryptoCurrency currency;
  final bool isFavorite;
  final ChartsBloc bloc;

  @override
  Widget build(BuildContext context) => Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: _SheetSafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ModalTopBar(
                  testId: "chart_modal_top_bar",
                  title: "",
                  onLeadingPressed: Navigator.of(context).pop,
                  leadingIcon: const Icon(Icons.close),
                  padding: const EdgeInsets.only(top: 18, left: 18),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: SafeArea(
                      top: false,
                      bottom: false,
                      child: Column(
                        children: [
                          ChartHeader(
                            bloc: bloc,
                            currency: currency,
                            chartHeight: 220,
                            chartPadding: 32,
                            centered: true,
                            favorite: false,
                          ),
                          const SizedBox(
                            height: 48,
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.max,
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: MediaQuery.of(context).size.width * 0.05,
                            children: [
                              if (canOpenBuySell) ...[
                                ActionButton(
                                  svgPath: "assets/new-ui/plus.svg",
                                  label: S.of(context).buy,
                                  maxSize: 80,
                                  onPressed: () {
                                    HapticFeedback.mediumImpact();
                                    openBuySellPage(context, BuySellPageMode.buy);
                                  },
                                ),
                                ActionButton(
                                  svgPath: "assets/new-ui/sell.svg",
                                  label: S.of(context).sell,
                                  maxSize: 80,
                                  onPressed: () {
                                    HapticFeedback.mediumImpact();
                                    openBuySellPage(context, BuySellPageMode.sell);
                                  },
                                ),
                              ],
                              if (swapCurrency != null)
                                ActionButton(
                                  svgPath: "assets/new-ui/exchange.svg",
                                  label: S.of(context).swap,
                                  maxSize: 80,
                                  onPressed: () {
                                    HapticFeedback.mediumImpact();
                                    final page = getIt.get<NewSwapPage>(param2: swapCurrency);
                                    showCupertinoModalBottomSheet(
                                      context: context,
                                      barrierColor: Colors.black.withAlpha(85),
                                      builder: (context) => Material(
                                        child: ModalNavigator(
                                          rootPage: page,
                                          parentContext: context,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ActionButton(
                                svgPath: "assets/new-ui/favorite.svg",
                                iconColor: isFavorite ? Colors.white : null,
                                backgroundGradient: isFavorite
                                    ? LinearGradient(
                                        colors: Theme.of(context).brightness == Brightness.dark
                                            ? [const Color(0xFFDF2626), const Color(0xFF980F0F)]
                                            : [const Color(0xFFEB5050), const Color(0xFFB22B2B)],
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                      )
                                    : null,
                                label: S.of(context).favorite,
                                maxSize: 80,
                                onPressed: () {
                                  HapticFeedback.mediumImpact();
                                  Navigator.of(context).pop(true);
                                },
                              ),
                            ],
                          ),
                          const SizedBox(
                            height: 32,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        
  void openBuySellPage(BuildContext context, BuySellPageMode mode) {
    Navigator.of(context).pop();
    final page = getIt.get<NewBuySellAmountPage>(
        param1: NewBuySellParams(mode: mode, initialCurrency: currency));
    showModalBottomSheet(
      useSafeArea: true,
      isScrollControlled: true,
      context: navigatorKey.currentContext!,
      builder: (modalContext) => ModalNavigator(
        rootPage: page,
        parentContext: modalContext,
      ),
    );
  }

  bool get canOpenBuySell => getIt.get<AppStore>().wallet!.balance.containsKey(currency);

  CryptoCurrency? get swapCurrency {
    const excluded = SwapCurrencyStore.excludeDepositCurrencies;
    if (!excluded.contains(currency)) {
      return currency;
    }
    return CryptoCurrency.all
        .where((c) => c.title == currency.title && !excluded.contains(c))
        .firstOrNull;
  }
}

class _SheetSafeArea extends StatelessWidget {
  const _SheetSafeArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final spansScreen = constraints.maxWidth >= MediaQuery.sizeOf(context).width;
      return MediaQuery.removePadding(
        context: context,
        removeLeft: !spansScreen,
        removeRight: !spansScreen,
        child: SafeArea(left: false, right: false, child: child),
      );
    },
  );
}
