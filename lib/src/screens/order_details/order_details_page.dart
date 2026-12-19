import 'package:cake_wallet/src/screens/order_details/cake_pay_detail_list_card_item.dart';
import 'package:cake_wallet/src/screens/trade_details/trade_details_status_item.dart';
import 'package:cake_wallet/src/widgets/alert_with_one_action.dart';
import 'package:cake_wallet/src/widgets/cake_pay_order_list_card.dart';
import 'package:cake_wallet/src/widgets/standard_list.dart';
import 'package:cake_wallet/src/widgets/standard_list_status_row.dart';
import 'package:cake_wallet/themes/core/material_base_theme.dart';
import 'package:cake_wallet/utils/show_bar.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/order_details_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/widgets/list_row.dart';
import 'package:cake_wallet/src/screens/trade_details/track_trade_list_item.dart';
import 'package:mobx/mobx.dart';

class OrderDetailsPage extends BasePage {
  OrderDetailsPage(this.orderDetailsViewModel);

  @override
  String get title => 'Order Details';

  final OrderDetailsViewModel orderDetailsViewModel;

  @override
  Widget body(BuildContext context) => OrderDetailsPageBody(orderDetailsViewModel, currentTheme);
}

class OrderDetailsPageBody extends StatefulWidget {
  OrderDetailsPageBody(this.orderDetailsViewModel, this.currentTheme);

  final OrderDetailsViewModel orderDetailsViewModel;
  final MaterialThemeBase currentTheme;

  @override
  OrderDetailsPageBodyState createState() =>
      OrderDetailsPageBodyState(orderDetailsViewModel, currentTheme);
}

class OrderDetailsPageBodyState extends State<OrderDetailsPageBody> {
  OrderDetailsPageBodyState(this.orderDetailsViewModel, this.currentTheme);

  final OrderDetailsViewModel orderDetailsViewModel;
  final MaterialThemeBase currentTheme;
  ReactionDisposer? _sessionExpiredReaction;
  ReactionDisposer? _openInMyCardsReaction;

  @override
  void initState() {
    super.initState();

    _sessionExpiredReaction = reaction<bool>(
      (_) => orderDetailsViewModel.isCakePaySessionExpired,
      (isExpired) {
        if (!isExpired) {
          return;
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) {
            return;
          }

          showPopUp<void>(
            context: context,
            builder: (dialogContext) => AlertWithOneAction(
              alertTitle: S.of(dialogContext).error,
              alertContent: S.of(dialogContext).cake_pay_session_expired,
              buttonText: S.of(dialogContext).ok,
              buttonAction: () => Navigator.of(dialogContext).pop(),
            ),
          );
        });
      },
      fireImmediately: true,
    );

    _openInMyCardsReaction = reaction<bool>(
      (_) => orderDetailsViewModel.canOpenInMyCards,
      (canOpen) {
        if (!canOpen) {
          return;
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
            return;
          }

          Navigator.of(context).pushReplacementNamed(Routes.cakePayCardsPage);
        });
      },
    );
  }

  @override
  void dispose() {
    _sessionExpiredReaction?.call();
    _openInMyCardsReaction?.call();
    orderDetailsViewModel.timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Observer(builder: (_) {
      final itemsCount = orderDetailsViewModel.items.length;
      return SectionStandardList(
          sectionCount: 1,
          itemCounter: (int _) => itemsCount,
          itemBuilder: (__, index) {
            final item = orderDetailsViewModel.items[index];

            if (item is DetailsListStatusItem) {
              return StandardListStatusRow(title: item.title, value: item.value);
            }

            if (item is CakePayDetailsListCardItem) {
              final cardImagePath = (item.cards.isNotEmpty) ? item.cards.first.cardImagePath : null;

              return CakePayOrderListCard(
                id: item.id,
                create: item.createdAt,
                price: item.price,
                quantity: item.quantity,
                pair: '${item.from} → ${item.to}',
                currentTheme: widget.currentTheme.type,
                onTap: item.onTap,
                backgroundImage: cardImagePath,
              );
            }

            if (item is TrackTradeListItem) {
              return GestureDetector(
                  onTap: item.onTap,
                  child: ListRow(title: '${item.title}', value: '${item.value}'));
            } else {
              return GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: '${item.value}'));
                    showBar<void>(context, S.of(context).copied_to_clipboard);
                  },
                  child: ListRow(title: '${item.title}', value: '${item.value}'));
            }
          });
    });
  }
}
