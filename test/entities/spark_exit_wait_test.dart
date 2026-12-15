import "package:cake_wallet/entities/spark_exit_history.dart";
import "package:cake_wallet/entities/spark_exit_quote.dart";
import "package:cake_wallet/entities/spark_exit_wait.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:flutter_test/flutter_test.dart";

SparkExitLeaf leaf(int? waitBlocks) => SparkExitLeaf(
  id: "$waitBlocks",
  amount: "",
  valueSat: 0,
  isCooperative: false,
  waitBlocks: waitBlocks,
);

SparkExitQuote quoteOf(List<SparkExitLeaf> leaves) => SparkExitQuote(
  isRebuild: false,
  destination: null,
  recoverableAmount: "",
  recoverableValue: null,
  feeAmount: "",
  failureMessage: null,
  leaves: leaves,
  skipped: const [],
);

void main() {
  setUpAll(() => S.current = const S());

  test("a wait reads in hours under two days, and in days after", () {
    expect(SparkExitWait.describe(3), "about an hour");
    expect(SparkExitWait.describe(144), "about 24 hours");
    expect(SparkExitWait.describe(1344), "about 9 days");
    expect(SparkExitWait.describe(3300), "about 23 days");
  });

  test("an exit waits as long as its slowest leaf", () {
    expect(quoteOf([leaf(1400), leaf(3300), leaf(null)]).waitBlocks, 3300);
    expect(quoteOf([leaf(null)]).waitBlocks, isNull);
    expect(quoteOf(const []).waitBlocks, isNull);
  });

  test("a step waiting on its timelock says roughly how long is left", () {
    final title = SparkExitHistory.titleFor({
      "isSparkExit": true,
      "sparkExitStep": "node",
      "sparkExitStepNumber": 7,
      "sparkExitStepCount": 16,
      "sparkExitState": "waitingForBlock",
      "sparkExitSpendableAtHeight": 979863,
      "sparkExitBlocksLeft": 1344,
    });

    expect(
      title,
      "Spark exit 7/16: publishing Spark tree (waiting until block 979863, about 9 days)",
    );
  });
}
