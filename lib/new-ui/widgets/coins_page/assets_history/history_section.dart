import "dart:async";

import "package:cake_wallet/cake_pay/src/services/cake_pay_service.dart";
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/balance_display_mode.dart';
import 'package:cake_wallet/entities/calculate_fiat_amount_raw.dart';
import 'package:cw_core/crypto_amount_format.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/anonpay_history_tile.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/history_order_tile.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/history_tile.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/history_trade_tile.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/payjoin_details_modal.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/payjoin_history_tile.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/assets_history/transaction_details_modal.dart';
import "package:cake_wallet/order/order.dart";
import "package:cake_wallet/order/order_provider_description.dart";
import 'package:cake_wallet/routes.dart';
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/utils/test_id.dart";
import 'package:cake_wallet/view_model/dashboard/anonpay_transaction_list_item.dart';
import 'package:cake_wallet/view_model/dashboard/dashboard_view_model.dart';
import 'package:cake_wallet/view_model/dashboard/date_section_item.dart';
import 'package:cake_wallet/view_model/dashboard/order_list_item.dart';
import 'package:cake_wallet/view_model/dashboard/payjoin_transaction_list_item.dart';
import 'package:cake_wallet/view_model/dashboard/trade_list_item.dart';
import 'package:cake_wallet/view_model/dashboard/transaction_list_item.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:intl/intl.dart';
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class HistorySection extends StatelessWidget {
  const HistorySection(
      {super.key,
      required this.dashboardViewModel,
      required this.short,
      required this.roundedTopSection});

  final DashboardViewModel dashboardViewModel;
  final bool short;
  final bool roundedTopSection;

  /// A history row is a single button node: every text inside it (direction,
  /// date, amounts) merges into one label.
  Widget _historyRow({required VoidCallback onTap, required Widget child}) => MergeSemantics(
        child: Semantics(
          identifier: TestId.fromKey(child.key),
          button: true,
          child: GestureDetector(onTap: onTap, child: child),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
        padding: EdgeInsets.only(left: 16.0, right: 16, top: short && roundedTopSection ? 18 : 0),
        sliver: Observer(
          builder: (_) {
            final localeName = Localizations.localeOf(context).toString();
            final items = short ? dashboardViewModel.itemsShort : dashboardViewModel.items;

            return (items.isEmpty)
                ? SliverPadding(
                    padding: EdgeInsets.only(top: 24),
                    sliver: SliverToBoxAdapter(
                      child: SizedBox(
                        height: 216,
                        child: Opacity(
                          opacity: 0.5,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 10,
                            children: [
                              CakeImageWidget(
                                imageUrl: "assets/new-ui/history.svg",
                                width: 40,
                                height: 40,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                              Text(
                                S.of(context).transactions_will_appear_here,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : SliverPadding(
                    padding: EdgeInsets.only(bottom: short ? 0 : 144),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        childCount: items.length,
                        (context, index) => Observer(builder: (_) {
                          final prevItem = index == 0 ? null : items[index - 1];
                          final topPadding = index == 0 ? 0.0 : 18.0;
                          final item = items[index];
                          final nextItem = index == items.length - 1 ? null : items[index + 1];

                          final roundedBottom = (nextItem == null || nextItem is DateSectionItem);
                          final roundedTop = roundedTopSection &&
                              (prevItem == null || prevItem is DateSectionItem);

                          if (item is TransactionListItem) {
                            final transaction = item.transaction;
                            final transactionType =
                                dashboardViewModel.getTransactionType(transaction);
                            final isPayjoin = transaction.additionalInfo['isPayjoin'] == true;

                            if (item.hasTokens && item.assetOfTransaction == null) {
                              return Container();
                            }

                            final noteTitle =
                                item.noteTitle(dashboardViewModel.historyNote(transaction));
                            final showAmountSign =
                                item.displayMode != BalanceDisplayMode.hiddenBalance &&
                                transaction.isReplaced != true &&
                                !transaction.amount.isZero;

                            CryptoCurrency? asset;
                            if (transaction.additionalInfo["isLightning"] == true)
                              asset = CryptoCurrency.btcln;
                            else
                              asset = item.assetOfTransaction;

                            return _historyRow(
                              onTap: () {
                                final page =
                                    getIt.get<TransactionDetailsModal>(param1: transaction);
                                showMaterialModalBottomSheet(
                                    backgroundColor: Colors.transparent,
                                    context: context,
                                    builder: (context) =>
                                        FractionallySizedBox(heightFactor: 0.9, child: page));
                              },
                              child: HistoryTile(
                                key: ValueKey("${short ? "home_page" : "history_modal"}_transaction_${index}_key"),
                                title: noteTitle.isEmpty
                                    ? item.formattedTitle + transactionType
                                    : noteTitle,
                                titleIsNote: noteTitle.isNotEmpty,
                                date: _formatTransactionDate(item.date, localeName),
                                amount: item.formattedCryptoAmount,
                                showAmountSign: showAmountSign,
                                amountFiat: item.formattedFiatAmount,
                                hasTokens: item.hasTokens,
                                chainIconPath: _getChainIconPath(),
                                roundedBottom: roundedBottom,
                                roundedTop: roundedTop,
                                bottomSeparator: !roundedBottom,
                                direction: item.displayDirection,
                                pending: item.transaction.isPending,
                                asset: asset,
                                badgeIconPath: isPayjoin ? 'assets/new-ui/payjoin.svg' : null,
                              ),
                            );
                          } else if (item is TradeListItem) {
                            final trade = item.trade;

                            return _historyRow(
                              onTap: () => Navigator.of(context)
                                  .pushNamed(Routes.tradeDetails, arguments: trade),
                              child: HistoryTradeTile(
                                from: trade.depositAmount.currency as CryptoCurrency,
                                to: trade.payoutAmount.currency as CryptoCurrency,
                                provider: trade.provider,
                                date: _formatTransactionDate(
                                    item.trade.createdAt ?? DateTime.now(), localeName),
                                amount: dashboardViewModel.balanceDisplayMode ==
                                        BalanceDisplayMode.hiddenBalance
                                    ? "---"
                                    : trade.depositAmount.toStringWithSymbol(fractionalDigits: 8),
                                receiveAmount: dashboardViewModel.balanceDisplayMode ==
                                        BalanceDisplayMode.hiddenBalance
                                    ? "---"
                                    : trade.payoutAmount.toStringWithSymbol(fractionalDigits: 8),
                                roundedBottom: roundedBottom,
                                roundedTop: roundedTop,
                                bottomSeparator: !roundedBottom,
                                swapState: trade.state,
                              ),
                            );
                          } else if (item is SpecificDateSectionItem) {
                            return Padding(
                                padding: EdgeInsets.only(left: 8.0, bottom: 8.0, top: topPadding),
                                child: Text(item.text,
                                    style: TextStyle(
                                        color: Theme.of(context).colorScheme.onSurfaceVariant)));
                          } else if (item is DateSectionItem) {
                            return Padding(
                                padding: EdgeInsets.only(left: 8.0, bottom: 8.0, top: topPadding),
                                child: Text(DateFormat("MMMM yyyy", localeName).format(item.date),
                                    style: TextStyle(
                                        color: Theme.of(context).colorScheme.onSurfaceVariant)));
                          } else if (item is OrderListItem) {
                            return _historyRow(
                              onTap: () => _openOrder(context, item.order),
                              child: HistoryOrderTile(
                                date: _formatTransactionDate(item.order.createdAt, localeName),
                                amount: item.orderFormattedAmount,
                                amountFiat: "",
                                roundedBottom: roundedBottom,
                                roundedTop: roundedTop,
                                bottomSeparator: !roundedBottom,
                              ),
                            );
                          } else if (item is PayjoinTransactionListItem) {
                            final session = item.session;
                            final direction = session.isSenderSession
                                ? TransactionDirection.outgoing
                                : TransactionDirection.incoming;
                            final isComplete =
                                session.status == 'success' && item.transaction?.isPending == false;
                            final pending = !isComplete &&
                                (session.status == 'inProgress' ||
                                    session.status == 'waiting' ||
                                    session.status == 'success');

                            return _historyRow(
                              onTap: () {
                                if (isComplete && item.transaction != null) {
                                  final page = getIt.get<TransactionDetailsModal>(
                                      param1: item.transaction);
                                  showModalBottomSheet(
                                      isScrollControlled: true,
                                      context: context,
                                      builder: (context) =>
                                          FractionallySizedBox(heightFactor: 0.9, child: page));
                                } else {
                                  final page = getIt.get<PayjoinDetailsModal>(
                                      param1: item.sessionId, param2: item.transaction);
                                  showModalBottomSheet(
                                      isScrollControlled: true,
                                      context: context,
                                      builder: (context) =>
                                          FractionallySizedBox(heightFactor: 0.9, child: page));
                                }
                              },
                              child: PayjoinHistoryTile(
                                  createdAt:
                                      _formatTransactionDate(session.inProgressSince!, localeName),
                                  amount: item.amount,
                                  amountFiat: _computeFiatAmount(item.amount.amount),
                                  direction: direction,
                                  pending: pending,
                                  roundedTop: roundedTop,
                                  roundedBottom: roundedBottom,
                                  bottomSeparator: !roundedBottom),
                            );
                          } else if (item is AnonpayTransactionListItem) {
                            final transactionInfo = item.transaction;

                            return _historyRow(
                                onTap: () => Navigator.of(context).pushNamed(
                                    Routes.anonPayDetailsPage,
                                    arguments: transactionInfo),
                                child: AnonpayHistoryTile(
                                    provider: transactionInfo.provider,
                                    createdAt: _formatTransactionDate(
                                        transactionInfo.createdAt, localeName),
                                    amount: transactionInfo.fiatAmount?.toString() ??
                                        (transactionInfo.amountTo?.toString() ?? ''),
                                    currency: transactionInfo.fiatAmount != null
                                        ? transactionInfo.fiatEquiv ?? ''
                                        : CryptoCurrency.fromFullName(transactionInfo.coinTo)
                                            .name
                                            .toUpperCase(),
                                    roundedTop: roundedTop,
                                    roundedBottom: roundedBottom,
                                    bottomSeparator: !roundedBottom));
                          } else
                            return Text(item.runtimeType.toString());
                        }),
                      ),
                    ),
                  );
          },
        ));
  }

  /// Opens the card in My Cards when it is listed there, otherwise the order details.
  Future<void> _openOrder(BuildContext context, Order order) async {
    final isCakePayOrder = order.orderProvider == OrderProviderDescription.cakePay;
    final navigator = Navigator.of(context, rootNavigator: true);
    DialogRoute<void>? loadingRoute;
    if (isCakePayOrder) {
      // The My Cards check pages through the API, so show progress while it runs.
      loadingRoute = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(
            key: ValueKey("history_cake_pay_order_loading_key"),
            child: CircularProgressIndicator(),
          ),
        ),
      );
      unawaited(navigator.push(loadingRoute));
    }

    var openInMyCards = false;
    var isStillOnTop = true;
    try {
      openInMyCards = await getIt.get<CakePayService>().canOpenOrderInMyCards(order);
    } finally {
      if (loadingRoute != null && loadingRoute.isActive) {
        isStillOnTop = loadingRoute.isCurrent;
        navigator.removeRoute(loadingRoute);
      }
    }

    if (!context.mounted || !isStillOnTop) {
      return;
    }

    if (openInMyCards) {
      await Navigator.of(context).pushNamed(Routes.cakePayCardsPage);
      return;
    }

    await Navigator.of(context).pushNamed(Routes.orderDetails, arguments: order);
  }

  String _computeFiatAmount(BigInt amount) {
    final settingsStore = dashboardViewModel.appStore.settingsStore;
    final price = dashboardViewModel.balanceViewModel.price;
    final cryptoAmount = double.parse(Money(amount, CryptoCurrency.btc).toString());
    final raw = calculateFiatAmountRaw(
      cryptoAmount: cryptoAmount,
      price: price,
    ).withLocalSeperator(settingsStore.languageCode);
    return settingsStore.fiatCurrency.formatFor(raw, isoCode: settingsStore.showFiatIsoCode);
  }

  String _getChainIconPath() {
    try {
      return CryptoCurrency.fromString(
              dashboardViewModel.wallet.currency.tag ?? dashboardViewModel.wallet.currency.title)
          .chainIconPath!;
    } catch (e) {
      return dashboardViewModel.wallet.currency.chainIconPath ?? "";
    }
  }

  String _formatTransactionDate(DateTime date, String localeName) {
    final time = DateFormat.Hm(localeName);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final thatDay = DateTime(date.year, date.month, date.day);
    final daysAgo = today.difference(thatDay).inDays;

    final timeStr = time.format(date);

    if (daysAgo == 0) {
      return timeStr;
    }

    if (daysAgo == 1) {
      return "${S.current.yesterday}, $timeStr";
    }

    if (daysAgo < 7) {
      final weekday = DateFormat.EEEE(localeName).format(date);
      return "$weekday, $timeStr";
    }

    if (date.year == now.year) {
      final dayMonth = DateFormat("d MMMM", localeName).format(date);
      return "$dayMonth, $timeStr";
    }

    final full = DateFormat("d MMM yyyy", localeName).format(date);
    return "$full, $timeStr";
  }
}
