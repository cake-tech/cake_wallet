import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/electrum_transaction_isolate.dart";
import "package:cw_bitcoin/raw_transaction_id.dart";
import "package:flutter_test/flutter_test.dart";

import "raw_tx_hex.dart";

void main() {
  // A real Litecoin HogEx, served with the MWEB flag.
  const hogExTxId = "d31c50c19bf3877535be5ea1b43335e828601e892bad57f51358f557f8d45f33";
  const hogExHex = "020000000008010dea82601c4be26e881a3146542a66e9abe0130fce107e807cbee3322f"
      "0903930000000000ffffffff016d2efe24312c000022582085af83797f0256efa9a6bba7a47964df15dd415f"
      "086ea46873f6e4b1d8647c650000000000";
  const p2wpkh = "00143333333333333333333333333333333333333333";

  test("a HogEx keeps its real txid and is not dropped", () async {
    expect(RawTransactionId.fromHex(hogExHex), hogExTxId);

    final parsed = await parseTransactions({
      hogExTxId: {"hex": hogExHex},
    });
    expect(parsed.keys, [hogExTxId]);
  });

  test("witnesses and MWEB data don't change the txid", () {
    final inputs = [RawInput(txid: "aa" * 32)];
    final outputs = [RawOutput(amount: 50000, scriptPubKey: p2wpkh)];
    final witnesses = [
      ["11", "02${"ab" * 32}"],
    ];
    final plain = rawTxHex(inputs: inputs, outputs: outputs);
    final expected = BtcTransaction.fromRaw(plain).txId();

    expect(RawTransactionId.fromHex(plain), expected);
    expect(
      RawTransactionId.fromHex(rawTxHex(inputs: inputs, outputs: outputs, witnesses: witnesses)),
      expected,
    );
    expect(
      RawTransactionId.fromHex(
        rawTxHex(inputs: inputs, outputs: outputs, witnesses: witnesses, mweb: "abcdef0123"),
      ),
      expected,
    );
  });

  test("a transaction with an 80-byte memo is not dropped", () async {
    String withMemo({List<List<String>>? witnesses}) => rawTxHex(
          inputs: [RawInput(txid: "aa" * 32)],
          outputs: [
            RawOutput(amount: 50000, scriptPubKey: p2wpkh),
            RawOutput(amount: 0, scriptPubKey: "6a4c50${"61" * 80}"),
          ],
          witnesses: witnesses,
        );
    final hex = withMemo(
      witnesses: [
        ["11", "02${"ab" * 32}"],
      ],
    );
    final txId = RawTransactionId.fromHex(withMemo())!;

    expect(
      await parseTransactions({
        txId: {"hex": hex},
      }),
      contains(txId),
    );
  });

  test("malformed hex has no txid", () {
    expect(RawTransactionId.fromHex(""), isNull);
    expect(RawTransactionId.fromHex("zz"), isNull);
    expect(RawTransactionId.fromHex(hogExHex.substring(0, 80)), isNull);
  });
}
