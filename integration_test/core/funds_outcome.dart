import "package:flutter_test/flutter_test.dart";

class FundsOutcome {
  static const marker = "FUNDS_RESULT";

  static void ok(WidgetTester tester, String chain, String detail) =>
      _write(tester, chain, "ok", detail);

  static void empty(WidgetTester tester, String chain, String detail) =>
      _write(tester, chain, "empty", detail);

  static void waiting(WidgetTester tester, String chain, String detail) =>
      _write(tester, chain, "waiting", detail);

  static void failed(
    WidgetTester tester,
    String chain,
    String detail, {
    bool provenFunded = false,
  }) => _write(tester, chain, statusFor(detail, provenFunded: provenFunded), detail);

  static String statusFor(String detail, {bool provenFunded = false}) {
    if (!provenFunded && _isWalletBalanceLow(detail)) {
      return "empty";
    }

    return _isChainTooSlowToSync(detail) ? "waiting" : "failed";
  }

  static bool needsFurtherReview(String detail, {bool provenFunded = false}) =>
      statusFor(detail, provenFunded: provenFunded) == "failed";

  static bool _isChainTooSlowToSync(String detail) =>
      detail.toLowerCase().contains("never became ready to send");

  // Low wallet balance is not a failure, we just need to add fundsss
  static bool _isWalletBalanceLow(String detail) {
    final wording = detail.toLowerCase();

    return wording.contains("not enough") ||
        wording.contains("wrong balance") ||
        wording.contains("insufficient") ||
        wording.contains("no spendable");
  }

  static void _write(WidgetTester tester, String chain, String status, String detail) {
    final clean = detail.replaceAll("\n", " ").replaceAll("|", "/").trim();

    tester.printToConsole("$marker|$chain|$status|$clean");
  }
}
