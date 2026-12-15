import "package:collection/collection.dart";

class SparkExitLeaf {
  const SparkExitLeaf({
    required this.id,
    required this.amount,
    required this.valueSat,
    required this.isCooperative,
    required this.waitBlocks,
  });

  final String id;
  final String amount;
  final int valueSat;

  final bool isCooperative;

  final int? waitBlocks;
}

class SparkExitSkippedLeaf {
  const SparkExitSkippedLeaf({
    required this.id,
    required this.amount,
    required this.valueSat,
    required this.reason,
    required this.isTooSmall,
  });

  final String id;
  final String amount;
  final int valueSat;
  final String reason;

  final bool isTooSmall;
}

class SparkExitQuote {
  const SparkExitQuote({
    required this.isRebuild,
    required this.destination,
    required this.recoverableAmount,
    required this.recoverableValue,
    required this.feeAmount,
    required this.failureMessage,
    required this.leaves,
    required this.skipped,
  });

  const SparkExitQuote.failed({required String this.failureMessage})
    : isRebuild = false,
      destination = null,
      recoverableAmount = null,
      recoverableValue = null,
      feeAmount = null,
      leaves = const [],
      skipped = const [];

  /// The blocks the exit waits on timelocks before its funds arrive: its slowest leaf's,
  /// since the leaves exit side by side. Null when no leaf says.
  int? get waitBlocks => leaves.map((leaf) => leaf.waitBlocks).whereType<int>().maxOrNull;

  /// An exit is already under way, and this quotes building it again at a new fee rate.
  final bool isRebuild;

  final String? destination;

  final String? recoverableAmount;

  final String? recoverableValue;
  final String? feeAmount;
  final String? failureMessage;
  final List<SparkExitLeaf> leaves;
  final List<SparkExitSkippedLeaf> skipped;

  bool get isWorthExiting => failureMessage == null;

  /// How many pieces a merge would swap: the ones still in Spark, whether worth exiting or
  /// too small. Cooperative leaves are already on-chain and other skipped leaves can't move.
  int get mergeableLeafCount =>
      leaves.where((leaf) => !leaf.isCooperative).length +
      skipped.where((leaf) => leaf.isTooSmall).length;

  /// How many pieces a merge leaves: one per power of two in their total, which is what the
  /// SDK swaps them for when merging for an exit.
  int get mergedLeafCount {
    final total =
        leaves
            .where((leaf) => !leaf.isCooperative)
            .fold<int>(0, (sum, leaf) => sum + leaf.valueSat) +
        skipped.where((leaf) => leaf.isTooSmall).fold<int>(0, (sum, leaf) => sum + leaf.valueSat);

    return total.toRadixString(2).replaceAll("0", "").length;
  }

  /// Merging would leave fewer pieces than there are now.
  bool get canMerge => !isRebuild && mergedLeafCount < mergeableLeafCount;
}
