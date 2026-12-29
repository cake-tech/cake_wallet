import "package:json_annotation/json_annotation.dart";

part "cake_pay_my_orders.g.dart";

@JsonSerializable(createToJson: false)
class CakePayMyOrdersPage {
  const CakePayMyOrdersPage({required this.orders, this.next});

  factory CakePayMyOrdersPage.fromJson(Map<String, dynamic> json) =>
      _$CakePayMyOrdersPageFromJson(json);

  @JsonKey(name: "results")
  final List<CakePayMyOrder> orders;
  @JsonKey(name: "next")
  final String? next;

  bool get hasNextPage => next != null;
}

@JsonSerializable(createToJson: false)
class CakePayMyOrder {
  const CakePayMyOrder({required this.orderId, required this.cards, this.voucherShareToken});

  factory CakePayMyOrder.fromJson(Map<String, dynamic> json) => _$CakePayMyOrderFromJson(json);

  @JsonKey(name: "order_id")
  final String orderId;
  @JsonKey(name: "voucher_share_token")
  final String? voucherShareToken;
  @JsonKey(name: "cards", defaultValue: <CakePayMyOrderCard>[])
  final List<CakePayMyOrderCard> cards;
}

@JsonSerializable(createToJson: false)
class CakePayMyOrderCard {
  const CakePayMyOrderCard({
    required this.cardId,
    required this.quantity,
    required this.currencyCode,
    required this.price,
    this.name,
    this.realName,
    this.imageUrl,
  });

  factory CakePayMyOrderCard.fromJson(Map<String, dynamic> json) =>
      _$CakePayMyOrderCardFromJson(json);

  @JsonKey(name: "card_id")
  final int cardId;
  @JsonKey(name: "quantity", defaultValue: 1)
  final int quantity;
  @JsonKey(name: "currency_code", defaultValue: "")
  final String currencyCode;
  @JsonKey(name: "price", fromJson: _priceWithoutCurrency)
  final String price;
  @JsonKey(name: "name")
  final String? name;
  @JsonKey(name: "real_name")
  final String? realName;
  @JsonKey(name: "card_image_url")
  final String? imageUrl;

  String get displayName => name ?? realName ?? "";

  // The API sends the price either as "25.00" or as "25.00 USD".
  static String _priceWithoutCurrency(String? raw) => (raw ?? "").trim().split(" ").first;
}
