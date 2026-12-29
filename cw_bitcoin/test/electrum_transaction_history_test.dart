import "package:cw_bitcoin/electrum_transaction_history.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:flutter_test/flutter_test.dart";

import "helpers/fixtures.dart";

ElectrumTransactionHistory _history() => ElectrumTransactionHistory(
      walletInfo: testWalletInfo("history_test"),
      password: "",
      encryptionFileUtils: encryptionFileUtilsFor(false),
    );

ElectrumTransactionInfo _tx({
  String id = "tx",
  int? account,
  int amount = 1000,
  bool isSilentPayment = false,
  bool isLightning = false,
}) =>
    testTxInfo(
      id,
      account: account,
      amount: amount,
      isSilentPayment: isSilentPayment,
      isLightning: isLightning,
    );

void main() {
  late ElectrumTransactionHistory history;

  setUp(() => history = _history());

  test("keeps one entry per account of the same transaction", () {
    history
      ..addOne(_tx(account: 0))
      ..addOne(_tx(account: 1));

    expect(history.transactions.keys, unorderedEquals(["tx:0", "tx:1"]));
    expect(history.entriesFor("tx").map((tx) => tx.accountIndex), unorderedEquals([0, 1]));
  });

  test("an account entry replaces the entry without an account", () {
    history
      ..addOne(_tx())
      ..addOne(_tx(account: 1));

    expect(history.transactions.keys, ["tx:1"]);
    expect(history.entriesFor("tx"), hasLength(1));
  });

  test("an entry without an account is ignored once an account entry exists", () {
    history
      ..addOne(_tx(account: 0))
      ..addOne(_tx());

    expect(history.transactions.keys, ["tx:0"]);
  });

  test("adding the same account again updates its entry", () {
    history
      ..addOne(_tx(account: 0, amount: 1000))
      ..addOne(_tx(account: 0, amount: 2000));

    expect(history.transactions, hasLength(1));
    expect(history.transactions["tx:0"]!.amount.amount.toInt(), 2000);
  });

  test("silent payment and lightning entries stay next to account entries", () {
    history
      ..addOne(_tx(account: 0))
      ..addOne(_tx(isSilentPayment: true))
      ..addOne(_tx(isLightning: true));

    expect(history.transactions.keys, unorderedEquals(["tx:0", "tx:sp", "tx:ln"]));
  });

  test("wallets without accounts keep a single entry under the plain id", () {
    history
      ..addOne(_tx(amount: 1000))
      ..addOne(_tx(amount: 2000));

    expect(history.transactions.keys, ["tx"]);
    expect(history.transactions["tx"]!.amount.amount.toInt(), 2000);
  });

  test("addMany stores entries under their own keys, not the given ones", () {
    history.addMany({"a": _tx(account: 0), "b": _tx(account: 1)});

    expect(history.transactions.keys, unorderedEquals(["tx:0", "tx:1"]));
  });

  test("entriesFor skips removed entries and other transactions", () {
    history
      ..addOne(_tx(account: 0))
      ..addOne(_tx(account: 1))
      ..addOne(_tx(id: "other", account: 0));

    history.transactions.remove("tx:0");

    expect(history.entriesFor("tx").map((tx) => tx.accountIndex), [1]);
    expect(history.entriesFor("unknown"), isEmpty);
  });
}
