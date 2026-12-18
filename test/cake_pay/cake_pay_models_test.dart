import "package:cake_wallet/cake_pay/src/models/cake_pay_my_orders.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_user_card.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_voucher.dart";
import "package:flutter_test/flutter_test.dart";

CakePayMyOrder _order(List<Map<String, dynamic>> cards, {String? token = "token"}) =>
    CakePayMyOrder.fromJson({"order_id": "order", "voucher_share_token": token, "cards": cards});

Map<String, dynamic> _line(int cardId, {int quantity = 1}) =>
    {"card_id": cardId, "quantity": quantity, "currency_code": "USD", "price": "25.00"};

void main() {
  group("CakePayMyOrderCard.price", () {
    test("keeps a plain price", () {
      expect(CakePayMyOrderCard.fromJson(_line(1)).price, "25.00");
    });

    test("drops the currency suffix", () {
      expect(CakePayMyOrderCard.fromJson({..._line(1), "price": "25.00 USD"}).price, "25.00");
    });
  });

  group("CakePayUserCard.fromOrders", () {
    test("creates one card per unit and skips orders without codes yet", () {
      final cards = CakePayUserCard.fromOrders([
        _order([_line(101, quantity: 2), _line(202)]),
        _order([_line(303)], token: null),
      ]);

      expect(cards.map((card) => (card.cardId, card.unitIndex, card.orderUnitIndex)), [
        (101, 0, 0),
        (101, 1, 1),
        (202, 0, 2),
      ]);
    });
  });

  group("CakePayUserCard.voucherFrom", () {
    test("matches vouchers by card_id and unit", () {
      final cards = CakePayUserCard.fromOrders([
        _order([_line(101, quantity: 2), _line(202)]),
      ]);
      const vouchers = [
        CakePayVoucher(cardId: 202, code: "CCCC"),
        CakePayVoucher(cardId: 101, code: "AAAA"),
        CakePayVoucher(cardId: 101, code: "BBBB"),
      ];

      expect(cards.map((card) => card.voucherFrom(vouchers)?.code), ["AAAA", "BBBB", "CCCC"]);
    });

    test("gives each line its own code when vouchers carry no card_id", () {
      final cards = CakePayUserCard.fromOrders([
        _order([_line(101), _line(202)]),
      ]);
      const vouchers = [
        CakePayVoucher(cardId: null, code: "AAAA"),
        CakePayVoucher(cardId: null, code: "BBBB"),
      ];

      expect(cards.map((card) => card.voucherFrom(vouchers)?.code), ["AAAA", "BBBB"]);
    });

    test("never reuses another unit's code when there are fewer vouchers than units", () {
      final cards = CakePayUserCard.fromOrders([
        _order([_line(101, quantity: 3)]),
      ]);
      const vouchers = [CakePayVoucher(cardId: 101, code: "AAAA")];

      expect(cards.map((card) => card.voucherFrom(vouchers)?.code), ["AAAA", null, null]);
    });
  });

  group("CakePayVoucher values", () {
    test("prefers the card number, then the code, then the link", () {
      const all = CakePayVoucher(cardId: 1, cardNumber: "4111", code: "CODE", url: "https://x");
      expect(all.primaryValue, "4111");
      expect(all.primaryValueKind, CakePayVoucherValueKind.cardNumber);
      expect(all.secondaryCode, "CODE");
      expect(all.secondaryUrl, "https://x");

      const codeAndUrl = CakePayVoucher(cardId: 1, code: "CODE", url: "https://x");
      expect(codeAndUrl.primaryValue, "CODE");
      expect(codeAndUrl.primaryValueKind, CakePayVoucherValueKind.code);
      expect(codeAndUrl.secondaryCode, isNull);
      expect(codeAndUrl.secondaryUrl, "https://x");

      const urlOnly = CakePayVoucher(cardId: 1, url: "https://x");
      expect(urlOnly.primaryValue, "https://x");
      expect(urlOnly.primaryValueKind, CakePayVoucherValueKind.redemptionLink);
      expect(urlOnly.secondaryUrl, isNull);
    });

    test("ignores empty values", () {
      const voucher = CakePayVoucher(cardId: 1, cardNumber: "", code: "CODE", url: "");
      expect(voucher.primaryValue, "CODE");
      expect(voucher.primaryValueKind, CakePayVoucherValueKind.code);
      expect(voucher.secondaryUrl, isNull);
    });
  });
}
