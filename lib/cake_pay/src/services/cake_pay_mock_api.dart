import "package:cake_wallet/cake_pay/src/cake_pay_exceptions.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_card.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_my_orders.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_order.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_user_credentials.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_vendor.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_voucher.dart";
import "package:cake_wallet/cake_pay/src/services/cake_pay_api.dart";
import "package:cake_wallet/cake_pay/src/services/cake_pay_service.dart";

class CakePayMockApi implements CakePayApi {
  factory CakePayMockApi(CakePayApi production) => _instance ??= CakePayMockApi._(production);

  CakePayMockApi._(this._production);

  static CakePayMockApi? _instance;

  static const confirmationDelay = Duration(seconds: 30);
  static const _latency = Duration(milliseconds: 600);
  static const _token = "mock-token";

  static const _usdPerCoin = {
    "BTC": 100000.0,
    "BTC_LN": 100000.0,
    "XMR": 200.0,
    "LTC": 100.0,
    "LTC_MWEB": 100.0,
    "ZEC_CHAIN": 50.0,
  };

  static const _catalogSize = 6;
  static const _catalogCountryCode = "US";

  final CakePayApi _production;
  final _orders = <_MockOrder>[];
  Future<List<_MockVendor>>? _catalog;
  var _nextOrderNumber = 1;

  @override
  Future<String> authenticateUser({required String email, required String apiKey}) async {
    await Future<void>.delayed(_latency);
    return email;
  }

  @override
  Future<CakePayUserCredentials> verifyEmail({
    required String email,
    required String code,
    required String apiKey,
  }) async {
    await Future<void>.delayed(_latency);
    return CakePayUserCredentials(email, _token);
  }

  @override
  Future<void> logoutUser({required String email, required String apiKey}) async {}

  @override
  Future<bool> isUnderMaintenance({required String apiKey}) async => false;

  @override
  Future<List<CakePayVendor>> getVendors({
    required String apiKey,
    required int page,
    required String countryCode,
    String? country,
    String? search,
    List<String>? vendorIds,
    bool? giftCards = true,
    bool? prepaidCards = true,
    bool? onDemand,
    bool? custom,
  }) async {
    await Future<void>.delayed(_latency);

    if (page > 1) {
      return [];
    }

    final catalog = await _loadCatalog();
    final query = search?.toLowerCase() ?? "";

    return catalog
        .map((mock) => mock.vendor)
        .where((vendor) => vendor.name.toLowerCase().contains(query))
        .where((vendor) => vendor.card!.type == CakePayCardType.prepaid
            ? prepaidCards != false
            : giftCards != false)
        .toList();
  }

  @override
  Future<CakePayOrder> createOrder({
    required String apiKey,
    required int cardId,
    required String price,
    required int quantity,
    required String userEmail,
    required String token,
    required bool confirmsNoVpn,
    required bool confirmsVoidedRefund,
    required bool confirmsTermsAgreed,
  }) async {
    await Future<void>.delayed(_latency);

    final order = _MockOrder(
      id: "mock-order-${_nextOrderNumber++}",
      vendor: await _vendorForCard(cardId),
      cardId: cardId,
      price: double.parse(price).toStringAsFixed(2),
      quantity: quantity,
      createdAt: DateTime.now(),
    );
    _orders.insert(0, order);

    return CakePayOrder.fromMap(_orderJson(order));
  }

  @override
  Future<String> simulatePayment({
    required String CSRFToken,
    required String authorization,
    required String orderId,
    required String token,
  }) async {
    await Future<void>.delayed(_latency);

    _findOrder(orderId).paidAt = DateTime.now();

    return "You just SIMULATED a buying of a gift card with ID: $orderId";
  }

  @override
  Future<CakePayOrder> getOrderById({required String orderId, required String token}) async {
    await Future<void>.delayed(_latency);
    return CakePayOrder.fromMap(_orderJson(_findOrder(orderId)));
  }

  @override
  Future<CakePayMyOrdersPage> getMyOrders({required String token, required int page}) async {
    await Future<void>.delayed(_latency);
    await _loadCatalog();

    return CakePayMyOrdersPage.fromJson({
      "next": null,
      "results": page > 1 ? [] : _orders.map(_myOrderJson).toList(),
    });
  }

  @override
  Future<CakePayRedemption> getRedemption({
    required String redemptionToken,
    required String token,
    bool checkOnly = false,
  }) async {
    await Future<void>.delayed(_latency);

    final order = _orders.where((order) => order.voucherShareToken == redemptionToken).firstOrNull;
    if (order == null || !order.isConfirmed) {
      throw const CakePayRedemptionLinkInvalidException();
    }

    if (order.vendor.isRedemptionBlocked) {
      return CakePayRedemption.fromJson({
        "allowed": false,
        "error_code": "VPN_OR_PROXY_BLOCKED",
        "message": "Mock: redemption is blocked while a VPN or proxy is detected.",
      });
    }

    return CakePayRedemption.fromJson({
      "allowed": true,
      "vouchers_list": checkOnly
          ? []
          : [for (var unit = 0; unit < order.quantity; unit++) _voucherJson(order, unit)],
    });
  }

  Future<List<_MockVendor>> _loadCatalog() => _catalog ??= _fetchCatalog();

  Future<List<_MockVendor>> _fetchCatalog() async {
    try {
      final vendors = await _production.getVendors(
        apiKey: CakePayService.cakePayApiKey,
        page: 1,
        countryCode: _catalogCountryCode,
      );
      const kinds = CakePayVoucherValueKind.values;
      final catalog = [
        for (final (index, vendor) in vendors.where((v) => v.card != null).take(_catalogSize).indexed)
          _MockVendor(
            vendor,
            kinds[index % kinds.length],
            isRedemptionBlocked: index == _catalogSize - 1,
          ),
      ];

      _seedPurchasedOrders(catalog);
      return catalog;
    } catch (_) {
      _catalog = null;
      rethrow;
    }
  }

  void _seedPurchasedOrders(List<_MockVendor> catalog) {
    for (final vendor in catalog) {
      _orders.add(
        _MockOrder(
          id: "mock-order-${_nextOrderNumber++}",
          vendor: vendor,
          cardId: vendor.card.id,
          price: (vendor.card.denominationItems.firstOrNull?.value ??
                  double.parse(vendor.card.minValue ?? "25"))
              .toStringAsFixed(2),
          quantity: 1,
          createdAt: DateTime.now(),
        )..paidAt = DateTime.fromMillisecondsSinceEpoch(0),
      );
    }
  }

  Future<_MockVendor> _vendorForCard(int cardId) async => (await _loadCatalog()).firstWhere(
    (vendor) => vendor.card.id == cardId,
    orElse: () => throw CakePayResponseException("Mock: unknown card $cardId"),
  );

  _MockOrder _findOrder(String orderId) => _orders.firstWhere(
    (order) => order.id == orderId,
    orElse: () => throw CakePayResponseException("Mock: unknown order $orderId"),
  );

  Map<String, dynamic> _orderJson(_MockOrder order) {
    final totalUsd = double.parse(order.price) * order.quantity;
    final invoiceTime = order.createdAt.millisecondsSinceEpoch;

    return {
      "order_id": order.id,
      "external_id": null,
      "amount_usd": totalUsd,
      "status": order.status,
      "vouchers": null,
      "cards": [
        {
          "card_id": order.cardId,
          "external_id": null,
          "price": order.price,
          "quantity": order.quantity,
          "subtotal": totalUsd.toStringAsFixed(2),
          "currency_code": "USD",
          "name": order.vendor.vendor.name,
          "card_image_url": order.vendor.card.cardImageUrl,
        },
      ],
      "payment_data": {
        for (final entry in _usdPerCoin.entries)
          entry.key: {
            "price": (totalUsd / entry.value).toStringAsFixed(8),
            "amount_from": totalUsd / entry.value,
            "address": "mock-${entry.key.toLowerCase()}-address",
            "paymentUrls": null,
          },
        "invoice_time": invoiceTime,
        "expiration_time": invoiceTime + const Duration(minutes: 15).inMilliseconds,
        "commission": 0,
      },
    };
  }

  Map<String, dynamic> _myOrderJson(_MockOrder order) => {
    "order_id": order.id,
    "voucher_share_token": order.isConfirmed ? order.voucherShareToken : null,
    "cards": [
      {
        "card_id": order.cardId,
        "quantity": order.quantity,
        "currency_code": "USD",
        "price": "${order.price} USD",
        "name": order.vendor.vendor.name,
        "card_image_url": order.vendor.card.cardImageUrl,
      },
    ],
  };

  Map<String, dynamic> _voucherJson(_MockOrder order, int unit) {
    final serial = "${order.id.hashCode.abs()}$unit".padRight(16, "7").substring(0, 16);

    return {
      "card_id": order.cardId,
      "redemption_instructions": order.vendor.card.howToUse,
      ...switch (order.vendor.voucherKind) {
        CakePayVoucherValueKind.cardNumber => {
          "cardNumber": serial,
          "pin": serial.substring(12),
          "cvv": serial.substring(0, 3),
        },
        CakePayVoucherValueKind.code => {"code": "MOCK-$serial", "pin": serial.substring(12)},
        CakePayVoucherValueKind.redemptionLink => {
          "url": "https://cakepay.com/mock-redeem/$serial",
        },
      },
    };
  }
}

class _MockVendor {
  _MockVendor(this.vendor, this.voucherKind, {required this.isRedemptionBlocked});

  final CakePayVendor vendor;
  final CakePayVoucherValueKind voucherKind;
  final bool isRedemptionBlocked;

  CakePayCard get card => vendor.card!;
}

class _MockOrder {
  _MockOrder({
    required this.id,
    required this.vendor,
    required this.cardId,
    required this.price,
    required this.quantity,
    required this.createdAt,
  });

  final String id;
  final _MockVendor vendor;
  final int cardId;
  final String price;
  final int quantity;
  final DateTime createdAt;
  DateTime? paidAt;

  String get voucherShareToken => "mock-voucher-$id";

  bool get isConfirmed =>
      paidAt != null && DateTime.now().difference(paidAt!) >= CakePayMockApi.confirmationDelay;

  String get status => switch (paidAt) {
    null => "new",
    _ when isConfirmed => "complete",
    _ => "purchase_processing",
  };
}
