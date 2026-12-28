import "package:cake_wallet/core/background_sync_transaction_queue.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_info.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";

class _Transaction extends TransactionInfo {
  _Transaction(String id, DateTime date, {bool isAmountKnown = true}) {
    this.id = id;
    this.date = date;
    amount = Money.fromInt(1000, CryptoCurrency.btc);
    direction = TransactionDirection.incoming;
    isPending = false;
    additionalInfo["isWalletDisplayAmountExact"] = isAmountKnown;
  }
}

void main() {
  final lastSync = DateTime(2026, 12, 20, 12);
  late BackgroundSyncTransactionQueue queue;

  Future<List<String>> sync(List<TransactionInfo> transactions) =>
      queue.take(transactions).map((tx) => tx.id).toList();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      "background_sync_last_trigger_wallet": lastSync.toIso8601String(),
    });
    queue = BackgroundSyncTransactionQueue(
      preferences: await SharedPreferences.getInstance(),
      walletName: "wallet",
    );
  });

  test("each new transaction is taken once, oldest first", () async {
    final transactions = [
      _Transaction("newer", lastSync.add(const Duration(hours: 2))),
      _Transaction("older", lastSync.add(const Duration(hours: 1))),
      _Transaction("seen", lastSync.subtract(const Duration(hours: 1))),
    ];

    expect(await sync(transactions), ["older", "newer"]);
    expect(await sync(transactions), isEmpty);
  });

  test("a pending transaction doesn't hold up newer ones, and is taken once it's known", () async {
    final date = lastSync.add(const Duration(hours: 1));
    final newer = _Transaction("newer", lastSync.add(const Duration(hours: 2)));

    expect(await sync([_Transaction("slow", date, isAmountKnown: false), newer]), ["newer"]);
    expect(await sync([_Transaction("slow", date, isAmountKnown: false), newer]), isEmpty);
    expect(await sync([_Transaction("slow", date), newer]), ["slow"]);
    expect(await sync([_Transaction("slow", date), newer]), isEmpty);
  });

  test("a pending transaction alone is taken exactly once when it's known", () async {
    final date = lastSync.add(const Duration(hours: 1));

    expect(await sync([_Transaction("slow", date, isAmountKnown: false)]), isEmpty);
    expect(await sync([_Transaction("slow", date)]), ["slow"]);
    expect(await sync([_Transaction("slow", date)]), isEmpty);
  });
}
