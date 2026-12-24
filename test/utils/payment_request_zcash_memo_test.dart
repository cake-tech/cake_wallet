import "dart:convert";

import "package:cake_wallet/utils/payment_request.dart";
import "package:flutter_test/flutter_test.dart";

/// Recipient address of the first valid example in ZIP-321.
const _address =
    "ztestsapling10yy2ex5dcqkclhc7z7yrnjq2z6feyjad56ptwlfgmy77dmaqqrl9gyhprdx59qgmsnyfska2kez";

String _encode(List<int> bytes) => base64Url.encode(bytes).replaceAll("=", "");

PaymentRequest _parse(String query) =>
    PaymentRequest.fromUri(Uri.parse("zcash:$_address?amount=1&$query"));

void main() {
  test("reads the memo from the ZIP-321 example instead of its display message", () {
    final request =
        _parse("memo=VGhpcyBpcyBhIHNpbXBsZSBtZW1vLg&message=Thank%20you%20for%20your%20purchase");

    expect(request.address, _address);
    expect(request.amount, "1");
    expect(request.scheme, "zcash");
    expect(request.note, "This is a simple memo.");
  });

  test("reads the Unicode memo from the ZIP-321 example", () {
    expect(
      _parse("memo=VGhpcyBpcyBhIHVuaWNvZGUgbWVtbyDinKjwn6aE8J-PhvCfjok").note,
      "This is a unicode memo ✨🦄🏆🎉",
    );
  });

  test("reads memos of up to 512 bytes, with any padding length", () {
    for (final length in [1, 2, 3, 4, 511, 512]) {
      final memo = "m" * length;
      expect(_parse("memo=${_encode(utf8.encode(memo))}").note, memo);
    }
  });

  test("drops the zeros that pad a memo", () {
    final padded = [...utf8.encode("Order 42"), ...List.filled(504, 0)];

    expect(_parse("memo=${_encode(padded)}").note, "Order 42");
  });

  test("keeps the message when the link has no memo", () {
    expect(_parse("message=Thanks").note, "Thanks");
    expect(_parse("memo=&message=Thanks").note, "Thanks");
    expect(_parse("memo=9g&message=Thanks").note, "Thanks", reason: "0xF6 means no memo");
    expect(_parse("label=Shop").note, "");
  });

  group("has no recipient when the memo", () {
    final memos = {
      "uses the standard base64 alphabet": "4pyo8J+mhPCfj4bwn46J",
      "is padded": "SGk=",
      "is cut off": "VGhpc",
      "is plain text": "Order%2042",
      "is longer than 512 bytes": _encode(utf8.encode("m" * 513)),
      "isn't text": _encode([0xF5, 1, 2, 3]),
    };

    for (final MapEntry(key: reason, value: memo) in memos.entries) {
      test(reason, () {
        final link = "zcash:$_address?amount=1&memo=$memo";

        for (final request in [
          PaymentRequest.fromUri(Uri.parse(link)),
          PaymentRequest.fromString(link),
        ]) {
          expect(request.address, "");
          expect(request.amount, "");
          expect(request.note, "");
        }
      });
    }
  });

  test("ignores a memo in links for other coins", () {
    final request = PaymentRequest.fromUri(Uri.parse("litecoin:ltc1q?memo=SGk&message=Thanks"));

    expect(request.note, "Thanks");
  });
}
