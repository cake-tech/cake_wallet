import "dart:convert";

import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_api_schema.dart";
import "package:flutter_test/flutter_test.dart";

import "../fixture.dart";

void main() {
  group("PegarouteChainsResponse", () {
    test("parses every chain in the captured fixture", () {
      final raw = fixtureMap("pegaroute", "chains");
      final rawChains = raw["chains"] as List<dynamic>;
      final chains = PegarouteChainsResponse.fromJson(raw).chains;

      expect(chains, hasLength(rawChains.length));
      for (var i = 0; i < rawChains.length; i++) {
        final rawChain = rawChains[i] as Map<String, dynamic>;
        expect(chains[i].id, rawChain["id"]);
        expect(chains[i].name, rawChain["name"]);
        expect(chains[i].chainId, rawChain["chainId"]);
      }
    });

    test("keeps the EVM chain id and leaves non-EVM chains null", () {
      final chains = PegarouteChainsResponse.fromJson(fixtureMap("pegaroute", "chains")).chains;
      final eth = chains.firstWhere((chain) => chain.id == "ETH");
      final btc = chains.firstWhere((chain) => chain.id == "BTC");

      expect(eth.chainId, 1);
      expect(btc.chainId, isNull);
    });
  });

  group("PegarouteTokensResponse", () {
    test("parses the captured BTC token list", () {
      final raw = fixtureMap("pegaroute", "tokens_btc");
      final response = PegarouteTokensResponse.fromJson(raw);

      expect(response.chain, raw["chain"]);
      expect(response.tokens, hasLength((raw["tokens"] as List).length));
      expect(response.tokens.single.id, "BTC");
      expect(response.tokens.single.symbol, "BTC");
    });

    test("parses the captured TRON token list with the upper-case contract", () {
      final raw = fixtureMap("pegaroute", "tokens_tron");
      final response = PegarouteTokensResponse.fromJson(raw);

      expect(response.chain, "TRON");
      expect(response.tokens.map((token) => token.id), contains("TRX"));
      expect(
        response.tokens.map((token) => token.id),
        contains("USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T"),
      );
    });
  });

  group("PegarouteRouteWarning", () {
    test("parses warning details and ignores unknown keys", () {
      final warning = PegarouteRouteWarning.fromJson({
        "provider": "instaswap",
        "code": "AMOUNT_TOO_LOW",
        "message": "below minimum",
        "userMessage": "Amount is below the minimum.",
        "retryable": true,
        "retryAfterSeconds": 5,
        "details": {
          "minAmount": "25.123456789",
          "maxAmount": "30",
          "token": "DOGE",
          "maxAmountDecimals": 8,
          "unknown": "ignored",
        },
      });

      expect(warning.details?.minAmount, "25.123456789");
      expect(warning.details?.maxAmount, "30");
      expect(warning.details?.token, "DOGE");
    });

    test("accepts a warning without details", () {
      final warning = PegarouteRouteWarning.fromJson({
        "provider": "instaswap",
        "code": "PROVIDER_UNAVAILABLE",
        "message": "unavailable",
        "userMessage": "Provider is unavailable.",
      });

      expect(warning.details, isNull);
    });
  });

  group("PegarouteQuoteResponse", () {
    test("parses the captured BTC to ETH quote field by field", () {
      final raw = fixtureMap("pegaroute", "quote_btc_eth");
      final response = PegarouteQuoteResponse.fromJson(raw);
      final rawRoutes = raw["routes"] as List<dynamic>;

      expect(response.quoteId, raw["quoteId"]);
      expect(response.expiresAt, DateTime.parse(raw["expiresAt"] as String));
      expect(response.routes, hasLength(rawRoutes.length));
      expect(response.warnings, hasLength((raw["warnings"] as List).length));

      for (var i = 0; i < rawRoutes.length; i++) {
        final rawRoute = rawRoutes[i] as Map<String, dynamic>;
        final route = response.routes[i];
        expect(route.provider, rawRoute["provider"]);
        expect(route.expectedOutput, rawRoute["expectedOutput"]);
        expect(route.estimatedTimeSeconds, rawRoute["estimatedTimeSeconds"]);
        expect(route.inputAmount, rawRoute["inputAmount"]);
        expect(route.minAmount, rawRoute["minAmount"]);
        expect(route.memo, rawRoute["memo"]);
        expect(route.router, rawRoute["router"]);
        expect(route.expiry, rawRoute["expiry"]?.toString());
      }
    });

    test("serializes the quote request with WALLET, FLOOR and quoteTimeout 5", () {
      const request = PegarouteQuoteRequest(
        fromChain: "BTC",
        fromToken: "BTC",
        toChain: "ETH",
        toToken: "ETH",
        amount: "0.01",
        senderAddress: "sender",
        destinationAddress: "destination",
        destinationMemo: "123",
      );

      expect(request.toJson(), {
        "fromChain": "BTC",
        "fromToken": "BTC",
        "toChain": "ETH",
        "toToken": "ETH",
        "amount": "0.01",
        "destinationAddress": "destination",
        "senderAddress": "sender",
        "destinationMemo": "123",
        "fundingType": "WALLET",
        "precisionHandling": "FLOOR",
        "quoteTimeout": "5",
      });
    });

    test("serializes providers sorted, lowercase and deduplicated, and omits null", () {
      const withoutProviders = PegarouteQuoteRequest(
        fromChain: "BTC",
        fromToken: "BTC",
        toChain: "ETH",
        toToken: "ETH",
        amount: "0.01",
      );
      const withProviders = PegarouteQuoteRequest(
        fromChain: "BTC",
        fromToken: "BTC",
        toChain: "ETH",
        toToken: "ETH",
        amount: "0.01",
        providers: ["Thorchain", " instaswap ", "THORCHAIN"],
      );

      expect(withoutProviders.toJson().containsKey("providers"), isFalse);
      expect(withProviders.toJson()["providers"], "instaswap,thorchain");
    });

    test("serializes userIp when set and omits it when absent", () {
      const withIp = PegarouteQuoteRequest(
        fromChain: "BTC",
        fromToken: "BTC",
        toChain: "ETH",
        toToken: "ETH",
        amount: "0.01",
        userIp: "infer",
      );
      const withoutIp = PegarouteQuoteRequest(
        fromChain: "BTC",
        fromToken: "BTC",
        toChain: "ETH",
        toToken: "ETH",
        amount: "0.01",
      );

      expect(withIp.toJson()["userIp"], "infer");
      expect(withoutIp.toJson().containsKey("userIp"), isFalse);
    });
  });

  group("PegarouteErrorResponse", () {
    test("parses the captured bad-chain error", () {
      final raw = fixtureMap("pegaroute", "error_bad_chain");
      final response = PegarouteErrorResponse.fromJson(raw);
      final rawError = raw["error"] as Map<String, dynamic>;

      expect(response.error.code, rawError["code"]);
      expect(response.error.message, rawError["message"]);
      expect(response.error.userMessage, rawError["userMessage"]);
      expect(response.error.retryable, rawError["retryable"]);
      expect(response.error.retryAfterSeconds, rawError["retryAfterSeconds"]);
      expect(PegarouteErrorResponse.messageOf(raw), rawError["userMessage"]);
    });

    test("falls back to message when userMessage is empty", () {
      final raw =
          jsonDecode(
                '{"error":{"code":"X","message":"fallback message","userMessage":"",'
                '"retryable":false,"retryAfterSeconds":null}}',
              )
              as Map<String, dynamic>;

      expect(PegarouteErrorResponse.messageOf(raw), "fallback message");
    });

    test("an unexpected error shape has no message instead of throwing", () {
      for (final error in [
        "text",
        <String, dynamic>{},
        <String, dynamic>{"code": 1, "message": 2, "userMessage": null},
      ]) {
        expect(PegarouteErrorResponse.messageOf({"error": error}), isNull);
      }
      expect(PegarouteErrorResponse.messageOf({}), isNull);
      expect(PegarouteErrorResponse.messageOf({"error": {"message": "only this"}}), "only this");
    });

    test("parses provider and details and tolerates malformed details", () {
      final valid =
          jsonDecode(
                '{"error":{"code":"AMOUNT_TOO_LOW","message":"Amount below minimum: 21.5355 DOGE",'
                '"userMessage":"The amount is too small.","retryable":false,"retryAfterSeconds":null,'
                '"provider":"swapspace","details":{"minAmount":"21.5355","token":"DOGE"}}}',
              )
              as Map<String, dynamic>;
      final parsed = PegarouteErrorResponse.fromJson(valid);
      expect(parsed.error.provider, "swapspace");
      expect(parsed.error.details?.minAmount, "21.5355");
      expect(parsed.error.details?.token, "DOGE");

      final malformed =
          jsonDecode(
                '{"error":{"code":"AMOUNT_TOO_LOW","message":"Amount below minimum: 21.5355 DOGE",'
                '"userMessage":"The amount is too small.","retryable":false,"retryAfterSeconds":null,'
                '"provider":"swapspace","details":"not-a-map"}}',
              )
              as Map<String, dynamic>;
      final tolerant = PegarouteErrorResponse.fromJson(malformed);
      expect(tolerant.error.details, isNull);
      expect(tolerant.error.provider, "swapspace");
      expect(tolerant.error.message, "Amount below minimum: 21.5355 DOGE");
      expect(PegarouteErrorResponse.messageOf(malformed), "The amount is too small.");
    });
  });

  group("PegarouteSwapResponse", () {
    test("parses the execution and exact TokenAmount baseUnits", () {
      final raw =
          jsonDecode(
                '{"transactionId":"swap-1","status":"pending","providerType":"api-provider",'
                '"route":{"provider":"instaswap","expectedOutput":"500","estimatedTimeSeconds":120},'
                '"execution":{"family":"utxo","mode":"payment-with-memo","to":"bc1qdeposit",'
                '"amount":{"display":"2","baseUnits":"200000000"},"memo":null,"gasRate":null},'
                '"provider":{"name":"instaswap","referenceId":"ref","details":{"a":1}}}',
              )
              as Map<String, dynamic>;

      final response = PegarouteSwapResponse.fromJson(raw);

      expect(response.transactionId, "swap-1");
      expect(response.execution.family, "utxo");
      expect(response.execution.mode, "payment-with-memo");
      expect(response.execution.amount!.display, "2");
      expect(response.execution.amount!.baseUnits, BigInt.parse("200000000"));
      expect(response.provider.name, "instaswap");
      expect(response.provider.referenceId, "ref");
      expect(response.provider.details, {"a": 1});
    });

    test("rejects a fractional baseUnits instead of rounding it", () {
      expect(
        () => PegarouteTokenAmount.fromJson({"display": "1", "baseUnits": "1.5"}),
        throwsFormatException,
      );
      expect(
        () => PegarouteTokenAmount.fromJson({"display": "1", "baseUnits": 1}),
        throwsFormatException,
      );
    });

    test("serializes the swap request query and body", () {
      final request = PegarouteSwapRequest(
        fromChain: "BTC",
        fromToken: "BTC",
        toChain: "ETH",
        toToken: "ETH",
        amount: "0.01",
        destinationAddress: "destination",
        senderAddress: "sender",
        quoteId: "quote-1",
        routeProvider: "instaswap",
        destinationMemo: "123",
      );

      expect(request.queryParameters, {"fundingType": "WALLET", "precisionHandling": "FLOOR"});
      expect(request.toJson(), {
        "fromChain": "BTC",
        "fromToken": "BTC",
        "toChain": "ETH",
        "toToken": "ETH",
        "amount": "0.01",
        "destinationAddress": "destination",
        "senderAddress": "sender",
        "quoteId": "quote-1",
        "routeProvider": "instaswap",
        "destinationMemo": "123",
      });
    });

    test("puts userIp in the swap body and not in the query", () {
      final request = PegarouteSwapRequest(
        fromChain: "BTC",
        fromToken: "BTC",
        toChain: "ETH",
        toToken: "ETH",
        amount: "0.01",
        destinationAddress: "destination",
        quoteId: "quote-1",
        routeProvider: "swapspace",
        userIp: "infer",
      );

      expect(request.queryParameters!.containsKey("userIp"), isFalse);
      expect(request.toJson()["userIp"], "infer");
    });
  });

  group("PegarouteSwapStatusResponse", () {
    test("parses internal status, output amount and error userMessage", () {
      final raw =
          jsonDecode(
                '{"transactionId":"swap-1","status":"fail","internalStatus":"failed",'
                '"input":{"chain":"BTC","token":"BTC","amount":"2","txHash":"source"},'
                '"output":{"chain":"ETH","token":"ETH","address":"0xabc","amount":"0.5",'
                '"txHash":"payout"},"error":{"code":"TRANSACTION_FAILED","message":"failed",'
                '"userMessage":"The swap failed."},"refund":null}',
              )
              as Map<String, dynamic>;

      final response = PegarouteSwapStatusResponse.fromJson(raw);

      expect(response.internalStatus, "failed");
      expect(response.input!.txHash, "source");
      expect(response.output!.amount, "0.5");
      expect(response.output!.txHash, "payout");
      expect(response.error!.userMessage, "The swap failed.");
      expect(response.refund, isNull);
    });

    test("parses a refund", () {
      final raw =
          jsonDecode(
                '{"transactionId":"swap-1","status":"fail","internalStatus":"failed",'
                '"input":{},"output":{},"error":null,'
                '"refund":{"status":"broadcasting","txHash":"refund-hash","chain":"BTC",'
                '"amount":"1.9"}}',
              )
              as Map<String, dynamic>;

      final response = PegarouteSwapStatusResponse.fromJson(raw);

      expect(response.refund!.status, "broadcasting");
      expect(response.refund!.txHash, "refund-hash");
      expect(response.refund!.amount, "1.9");
    });
  });

  test("txhash request carries only txHash", () {
    const request = PegarouteTxHashRequest(id: "swap-1", txHash: "0xhash");

    expect(request.path(), "/swap/swap-1/txhash");
    expect(request.toJson(), {"txHash": "0xhash"});
  });

  group("PegarouteTxHashResponse", () {
    test("decodes recorded and literal submitted status", () {
      final response = PegarouteTxHashResponse.fromJson({
        "transactionId": "swap-1",
        "status": "submitted",
        "txHash": "0xhash",
        "recorded": true,
      });

      expect(response.transactionId, "swap-1");
      expect(response.status, "submitted");
      expect(response.txHash, "0xhash");
      expect(response.recorded, isTrue);
    });

    test("defaults recorded to true when the old server omits it", () {
      final response = PegarouteTxHashResponse.fromJson({
        "transactionId": "swap-1",
        "status": "submitted",
        "txHash": "0xhash",
      });

      expect(response.recorded, isTrue);
    });

    test("decodes recorded false and any internal status", () {
      for (final status in ["executing", "confirming", "completed", "failed", "refunded"]) {
        final response = PegarouteTxHashResponse.fromJson({
          "transactionId": "swap-1",
          "status": status,
          "txHash": "0xhash",
          "recorded": false,
        });

        expect(response.status, status);
        expect(response.recorded, isFalse);
      }
    });
  });
}
