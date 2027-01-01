import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  final twoBtc = Money.parse("2", CryptoCurrency.btc);
  final fiveHundredXmr = Money.parse("500", CryptoCurrency.xmr);

  group("FloatingRateRequest", () {
    test("the deposit amount fixes the deposit side", () {
      final request = FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr);

      expect(request.depositCurrency, CryptoCurrency.btc);
      expect(request.payoutCurrency, CryptoCurrency.xmr);
      expect(request.amount, twoBtc);
    });
  });

  group("FixedRateRequest", () {
    test("the payout amount fixes the payout side", () {
      final request = FixedRateRequest(depositCurrency: CryptoCurrency.btc, payoutAmount: fiveHundredXmr);

      expect(request.depositCurrency, CryptoCurrency.btc);
      expect(request.payoutCurrency, CryptoCurrency.xmr);
      expect(request.amount, fiveHundredXmr);
    });
  });

  group("isSameQuery", () {
    test("the same pair and kind is the same query whatever the amount", () {
      expect(
        FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr).isSameQuery(
          FloatingRateRequest(
            depositAmount: Money.parse("0.5", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.xmr,
          ),
        ),
        isTrue,
      );
      expect(
        FixedRateRequest(depositCurrency: CryptoCurrency.btc, payoutAmount: fiveHundredXmr).isSameQuery(
          FixedRateRequest(
            depositCurrency: CryptoCurrency.btc,
            payoutAmount: Money.parse("1", CryptoCurrency.xmr),
          ),
        ),
        isTrue,
      );
    });

    test("floating and fixed rates for the same pair are different queries", () {
      final floating = FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr);
      final fixed = FixedRateRequest(depositCurrency: CryptoCurrency.btc, payoutAmount: fiveHundredXmr);

      expect(floating.isSameQuery(fixed), isFalse);
      expect(fixed.isSameQuery(floating), isFalse);
    });

    test("a different deposit or payout currency is a different query", () {
      final request = FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr);

      expect(
        request.isSameQuery(
          FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.eth),
        ),
        isFalse,
      );
      expect(
        request.isSameQuery(
          FloatingRateRequest(
            depositAmount: Money.parse("2", CryptoCurrency.ltc),
            payoutCurrency: CryptoCurrency.xmr,
          ),
        ),
        isFalse,
      );
    });

    test("the reversed pair is a different query", () {
      expect(
        FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr).isSameQuery(
          FloatingRateRequest(depositAmount: fiveHundredXmr, payoutCurrency: CryptoCurrency.btc),
        ),
        isFalse,
      );
    });
  });

  group("equality", () {
    test("the same query for the same amount is equal", () {
      final request = FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr);
      final same = FloatingRateRequest(
        depositAmount: Money.parse("2.0", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.xmr,
      );

      expect(request, same);
      expect(request.hashCode, same.hashCode);
    });

    test("the same query for a different amount is not equal", () {
      expect(
        FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr),
        isNot(
          FloatingRateRequest(
            depositAmount: Money.parse("0.5", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.xmr,
          ),
        ),
      );
      expect(
        FixedRateRequest(depositCurrency: CryptoCurrency.btc, payoutAmount: fiveHundredXmr),
        isNot(
          FixedRateRequest(
            depositCurrency: CryptoCurrency.btc,
            payoutAmount: Money.parse("1", CryptoCurrency.xmr),
          ),
        ),
      );
    });

    test("floating and fixed requests are never equal", () {
      expect(
        FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.btc),
        isNot(FixedRateRequest(depositCurrency: CryptoCurrency.btc, payoutAmount: twoBtc)),
      );
    });
  });

  group("toJson", () {
    test("a floating request logs the deposit amount", () {
      expect(
        FloatingRateRequest(depositAmount: twoBtc, payoutCurrency: CryptoCurrency.xmr).toJson(),
        {
          "depositCurrency": CryptoCurrency.btc.serialized,
          "payoutCurrency": CryptoCurrency.xmr.serialized,
          "amount": twoBtc.serialized,
          "isFixedRate": false,
          "isExternalSend": false,
          "isSwapAll": false,
        },
      );
    });

    test("a fixed request logs the payout amount", () {
      expect(
        FixedRateRequest(depositCurrency: CryptoCurrency.btc, payoutAmount: fiveHundredXmr).toJson(),
        {
          "depositCurrency": CryptoCurrency.btc.serialized,
          "payoutCurrency": CryptoCurrency.xmr.serialized,
          "amount": fiveHundredXmr.serialized,
          "isFixedRate": true,
          "isExternalSend": false,
          "isSwapAll": false,
        },
      );
    });
  });

  group("TradeRequest.rateRequest", () {
    TradeRequest tradeRequest({required bool isFixedRate}) => TradeRequest(
      refundAddress: "refund-address",
      payoutAddress: "payout-address",
      depositAmount: twoBtc,
      payoutAmount: fiveHundredXmr,
      isFixedRate: isFixedRate,
    );

    test("a floating trade re-quotes its deposit amount", () {
      final request = tradeRequest(isFixedRate: false).rateRequest;

      expect(request, isA<FloatingRateRequest>());
      expect((request as FloatingRateRequest).depositAmount, twoBtc);
      expect(request.payoutCurrency, CryptoCurrency.xmr);
    });

    test("a fixed trade re-quotes its payout amount", () {
      final request = tradeRequest(isFixedRate: true).rateRequest;

      expect(request, isA<FixedRateRequest>());
      expect((request as FixedRateRequest).payoutAmount, fiveHundredXmr);
      expect(request.depositCurrency, CryptoCurrency.btc);
    });
  });

  group("TradeRequest", () {
    test("an empty extra id is dropped, since providers reject it", () {
      final request = TradeRequest(
        refundAddress: "refund-address",
        payoutAddress: "payout-address",
        depositAmount: twoBtc,
        payoutAmount: fiveHundredXmr,
        isFixedRate: false,
        toAddressExtraId: "",
      );

      expect(request.toAddressExtraId, isNull);
    });

    test("a real extra id is kept", () {
      final request = TradeRequest(
        refundAddress: "refund-address",
        payoutAddress: "payout-address",
        depositAmount: twoBtc,
        payoutAmount: fiveHundredXmr,
        isFixedRate: false,
        toAddressExtraId: "memo",
      );

      expect(request.toAddressExtraId, "memo");
    });
  });

  group("isExternalSend", () {
    test("isSameQuery includes the external-send flag", () {
      final internal = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
      );
      final external = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
        isExternalSend: true,
      );

      expect(internal.isSameQuery(external), isFalse);
      expect(external.isSameQuery(internal), isFalse);
      expect(
        external.isSameQuery(
          FloatingRateRequest(
            depositAmount: Money.parse("0.5", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.xmr,
            isExternalSend: true,
          ),
        ),
        isTrue,
      );
    });

    test("equality and hashCode include the external-send flag", () {
      final internal = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
      );
      final external = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
        isExternalSend: true,
      );
      final externalAgain = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
        isExternalSend: true,
      );

      expect(internal, isNot(external));
      expect(internal.hashCode, isNot(external.hashCode));
      expect(external, externalAgain);
      expect(external.hashCode, externalAgain.hashCode);
    });

    test("a different refund address is a different query", () {
      FloatingRateRequest external(String refundAddress) => FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
        isExternalSend: true,
        refundAddress: refundAddress,
      );

      expect(external("refund-a"), external("refund-a"));
      expect(external("refund-a"), isNot(external("refund-b")));
      expect(external("refund-a").isSameQuery(external("refund-b")), isFalse);
    });

    test("TradeRequest passes the refund address on only for external sends", () {
      RateRequest rateRequest({required bool isFixedRate, required bool isExternalSend}) =>
          TradeRequest(
            refundAddress: "refund-address",
            payoutAddress: "payout-address",
            depositAmount: twoBtc,
            payoutAmount: fiveHundredXmr,
            isFixedRate: isFixedRate,
            isExternalSend: isExternalSend,
          ).rateRequest;

      for (final isFixedRate in [false, true]) {
        final external = rateRequest(isFixedRate: isFixedRate, isExternalSend: true);
        final internal = rateRequest(isFixedRate: isFixedRate, isExternalSend: false);

        expect(external.refundAddress, "refund-address");
        expect(internal.refundAddress, isNull);
        expect(internal.toJson().containsKey("refundAddress"), isFalse);
      }
    });

    test("toJson includes the external-send flag", () {
      expect(
        FloatingRateRequest(
          depositAmount: twoBtc,
          payoutCurrency: CryptoCurrency.xmr,
          isExternalSend: true,
        ).toJson()["isExternalSend"],
        isTrue,
      );
      expect(
        FixedRateRequest(
          depositCurrency: CryptoCurrency.btc,
          payoutAmount: fiveHundredXmr,
          isExternalSend: true,
        ).toJson()["isExternalSend"],
        isTrue,
      );
    });

    test("TradeRequest carries isExternalSend into its rateRequest and JSON", () {
      final request = TradeRequest(
        refundAddress: "refund-address",
        payoutAddress: "payout-address",
        depositAmount: twoBtc,
        payoutAmount: fiveHundredXmr,
        isFixedRate: false,
        isExternalSend: true,
      );

      expect(request.isExternalSend, isTrue);
      expect(request.rateRequest.isExternalSend, isTrue);
      expect(request.toJson()["isExternalSend"], isTrue);
    });
  });

  group("isSwapAll", () {
    test("isSameQuery includes the swap-all flag", () {
      final normal = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
      );
      final swapAll = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
        isSwapAll: true,
      );

      expect(normal.isSameQuery(swapAll), isFalse);
      expect(swapAll.isSameQuery(normal), isFalse);
      expect(
        swapAll.isSameQuery(
          FloatingRateRequest(
            depositAmount: Money.parse("0.5", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.xmr,
            isSwapAll: true,
          ),
        ),
        isTrue,
      );
    });

    test("equality and hashCode include the swap-all flag", () {
      final normal = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
      );
      final swapAll = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
        isSwapAll: true,
      );
      final swapAllAgain = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
        isSwapAll: true,
      );

      expect(normal, isNot(swapAll));
      expect(normal.hashCode, isNot(swapAll.hashCode));
      expect(swapAll, swapAllAgain);
      expect(swapAll.hashCode, swapAllAgain.hashCode);
    });

    test("toJson includes the swap-all flag", () {
      expect(
        FloatingRateRequest(
          depositAmount: twoBtc,
          payoutCurrency: CryptoCurrency.xmr,
          isSwapAll: true,
        ).toJson()["isSwapAll"],
        isTrue,
      );
      expect(
        FixedRateRequest(
          depositCurrency: CryptoCurrency.btc,
          payoutAmount: fiveHundredXmr,
          isSwapAll: true,
        ).toJson()["isSwapAll"],
        isTrue,
      );
    });

    test("TradeRequest carries isSwapAll into its rateRequest and JSON", () {
      final request = TradeRequest(
        refundAddress: "refund-address",
        payoutAddress: "payout-address",
        depositAmount: twoBtc,
        payoutAmount: fiveHundredXmr,
        isFixedRate: false,
        isSwapAll: true,
      );

      expect(request.isSwapAll, isTrue);
      expect(request.rateRequest.isSwapAll, isTrue);
      expect(request.toJson()["isSwapAll"], isTrue);
    });
  });

  group("confidentialMode", () {
    test("isSameQuery includes the confidential mode", () {
      final standard = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
      );
      final private = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
        confidentialMode: ConfidentialMode.private,
      );
      final zk = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
        confidentialMode: ConfidentialMode.zk,
      );

      expect(standard.confidentialMode, ConfidentialMode.standard);
      expect(standard.isSameQuery(private), isFalse);
      expect(private.isSameQuery(standard), isFalse);
      expect(private.isSameQuery(zk), isFalse);
      expect(
        private.isSameQuery(
          FloatingRateRequest(
            depositAmount: Money.parse("0.5", CryptoCurrency.btc),
            payoutCurrency: CryptoCurrency.xmr,
            confidentialMode: ConfidentialMode.private,
          ),
        ),
        isTrue,
      );
    });

    test("equality and hashCode include the confidential mode", () {
      final standard = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
      );
      final private = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
        confidentialMode: ConfidentialMode.private,
      );
      final privateAgain = FixedRateRequest(
        depositCurrency: CryptoCurrency.btc,
        payoutAmount: fiveHundredXmr,
        confidentialMode: ConfidentialMode.private,
      );

      expect(standard, isNot(private));
      expect(standard.hashCode, isNot(private.hashCode));
      expect(private, privateAgain);
      expect(private.hashCode, privateAgain.hashCode);
    });

    test("standard JSON logging is unchanged and a private mode is included", () {
      final standard = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
      );
      final private = FloatingRateRequest(
        depositAmount: twoBtc,
        payoutCurrency: CryptoCurrency.xmr,
        confidentialMode: ConfidentialMode.private,
      );

      expect(standard.toJson().containsKey("confidentialMode"), isFalse);
      expect(
        private.toJson(),
        {
          "depositCurrency": CryptoCurrency.btc.serialized,
          "payoutCurrency": CryptoCurrency.xmr.serialized,
          "amount": twoBtc.serialized,
          "isFixedRate": false,
          "isExternalSend": false,
          "isSwapAll": false,
          "confidentialMode": "private",
        },
      );
    });

    test("TradeRequest carries the confidential mode into its rateRequest and JSON", () {
      final request = TradeRequest(
        refundAddress: "refund-address",
        payoutAddress: "payout-address",
        depositAmount: twoBtc,
        payoutAmount: fiveHundredXmr,
        isFixedRate: false,
        confidentialMode: ConfidentialMode.zk,
      );

      expect(request.confidentialMode, ConfidentialMode.zk);
      expect(request.rateRequest.confidentialMode, ConfidentialMode.zk);
      expect(request.toJson()["confidentialMode"], "zk");
      expect(
        TradeRequest(
          refundAddress: "refund-address",
          payoutAddress: "payout-address",
          depositAmount: twoBtc,
          payoutAmount: fiveHundredXmr,
          isFixedRate: false,
        ).toJson().containsKey("confidentialMode"),
        isFalse,
      );
    });
  });
}
