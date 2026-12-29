import "package:cake_wallet/cake_pay/src/models/cake_pay_my_orders.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_voucher.dart";

/// A single purchased gift card (one unit of an order line), built from `GET /api/orders/my_orders/`.
class CakePayUserCard {
  const CakePayUserCard({
    required this.orderId,
    required this.redemptionToken,
    required this.cardId,
    required this.unitIndex,
    required this.orderUnitIndex,
    required this.name,
    required this.currencyCode,
    required this.price,
    this.imageUrl,
  });

  final String orderId;

  /// `voucher_share_token` of the order, used to reveal the codes.
  final String redemptionToken;
  final int cardId;

  /// Position of this card among the units of [cardId] within the order, used to pick its voucher.
  final int unitIndex;

  /// Position of this card among all units of the order, used when vouchers carry no `card_id`.
  final int orderUnitIndex;
  final String name;
  final String currencyCode;

  /// Face value as sent by the API, kept as a string to avoid floating point amounts.
  final String price;
  final String? imageUrl;

  String get valueLabel => "$price $currencyCode";

  String get uniqueKey => "$orderId:$cardId:$unitIndex";

  CakePayVoucher? voucherFrom(List<CakePayVoucher> vouchers) {
    final matching = vouchers.where((v) => v.cardId == cardId).toList(growable: false);
    if (matching.isNotEmpty) {
      // Never reuse another unit's code: without a voucher for this unit there is nothing to show.
      return unitIndex < matching.length ? matching[unitIndex] : null;
    }

    // `card_id` is optional on vouchers; those are listed in order across all lines of the order.
    final unlabeled = vouchers.where((v) => v.cardId == null).toList(growable: false);
    return orderUnitIndex < unlabeled.length ? unlabeled[orderUnitIndex] : null;
  }

  /// Expands the orders returned by the API into one entry per purchased unit. Orders without a
  /// `voucher_share_token` have no codes yet and are skipped.
  static List<CakePayUserCard> fromOrders(List<CakePayMyOrder> orders) {
    final result = <CakePayUserCard>[];

    for (final order in orders) {
      final token = order.voucherShareToken;
      if (token == null || token.isEmpty) {
        continue;
      }

      final unitsPerCard = <int, int>{};
      var orderUnitIndex = 0;
      for (final line in order.cards) {
        for (var i = 0; i < line.quantity; i++) {
          final unitIndex = unitsPerCard[line.cardId] ?? 0;
          unitsPerCard[line.cardId] = unitIndex + 1;

          result.add(
            CakePayUserCard(
              orderId: order.orderId,
              redemptionToken: token,
              cardId: line.cardId,
              unitIndex: unitIndex,
              orderUnitIndex: orderUnitIndex++,
              name: line.displayName,
              currencyCode: line.currencyCode,
              price: line.price,
              imageUrl: line.imageUrl,
            ),
          );
        }
      }
    }

    return result;
  }
}
