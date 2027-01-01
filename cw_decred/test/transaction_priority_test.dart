import "package:cw_decred/transaction_priority.dart";
import "package:flutter_test/flutter_test.dart";

// The app localizes priority titles by exact English title (see
// lib/entities/transaction_priority_localization.dart), but the Linux/macOS
// cakewallet configure omits --decred, so the app test cannot import this
// package and mirrors these strings instead. Pinning the real class here
// means a new, renamed or relabeled Decred priority fails this test and
// forces the localization map and that mirror to be updated with it.
void main() {
  test("Decred priority titles and labels are pinned for localization", () {
    expect(DecredTransactionPriority.all.length, 3);
    expect(
      DecredTransactionPriority.all.map((priority) => priority.title).toSet(),
      {"Slow", "Medium", "Fast"},
    );
    expect(
      {for (final priority in DecredTransactionPriority.all) priority.title: priority.toString()},
      {"Slow": "Slow ~24hrs", "Medium": "Medium", "Fast": "Fast"},
    );
    expect(DecredTransactionPriority.slow.labelWithRate(2), "Slow ~24hrs (2 atom/byte)");
    expect(DecredTransactionPriority.slow.raw, 0);
    expect(DecredTransactionPriority.medium.raw, 1);
    expect(DecredTransactionPriority.fast.raw, 2);
  });
}
