import "package:cake_wallet/exchange/provider/oneinch/oneinch_api_schema.dart";
import "package:flutter_test/flutter_test.dart";

import "../fixture.dart";

void main() {
  test("OneInchQuoteResponse parses the quoted amount", () {
    final raw = fixtureMap("oneinch", "quote");
    final quote = OneInchQuoteResponse.fromJson(raw);

    expect(quote.dstAmount, BigInt.parse(raw["dstAmount"] as String));
  });

  test("OneInchSwapResponse parses the transaction to sign", () {
    final raw = fixtureMap("oneinch", "swap");
    final rawTx = raw["tx"] as Map<String, dynamic>;
    final swap = OneInchSwapResponse.fromJson(raw);

    expect(swap.dstAmount, BigInt.parse(raw["dstAmount"] as String));
    expect(swap.tx.to, rawTx["to"]);
    expect(swap.tx.data, rawTx["data"]);
    expect(swap.tx.value, BigInt.parse(rawTx["value"] as String));
  });

  test("OneInchSwapRequest stringifies every value, which Uri.https needs", () {
    final request = OneInchSwapRequest(
      src: "0xsrc",
      dst: "0xdst",
      amount: BigInt.from(100),
      from: "0xfrom",
      origin: "0xfrom",
      receiver: "0xreceiver",
      chainId: 8453,
      slippage: "1",
      disableEstimate: true,
    );

    expect(request.path(), "/swap/v6.1/8453/swap");
    expect(request.toJson(), {
      "src": "0xsrc",
      "dst": "0xdst",
      "amount": "100",
      "from": "0xfrom",
      "origin": "0xfrom",
      "receiver": "0xreceiver",
      "slippage": "1",
      "disableEstimate": "true",
    });
  });
}
