import "dart:async";

import "package:cake_wallet/entities/spark_exit_quote.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/spark_exit/spark_exit_info_page.dart";
import "package:cake_wallet/new-ui/viewmodels/spark_exit/spark_exit_controller.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

const _continueKey = ValueKey("spark_unilateral_exit_continue_button_key");
const _onlineCardKey = ValueKey("spark_exit_operators_online_card_key");
const _withdrawKey = ValueKey("spark_exit_go_to_withdraw_button_key");
const _simulateOfflineKey = ValueKey("spark_exit_simulate_offline_toggle_key");
const _mergeCardKey = ValueKey("spark_exit_merge_card_key");
const _mergeButtonKey = ValueKey("spark_exit_merge_button_key");
const _leafPreparation = "Leaf Preparation (optional)";
const _needsOnline = "Needs Spark to be online";

SparkExitLeaf _leaf(String id, int valueSat, {int? waitBlocks}) => SparkExitLeaf(
  id: id,
  amount: "$valueSat sats",
  valueSat: valueSat,
  isCooperative: false,
  waitBlocks: waitBlocks,
);

SparkExitSkippedLeaf _tooSmall(String id, int valueSat) => SparkExitSkippedLeaf(
  id: id,
  amount: "$valueSat sats",
  valueSat: valueSat,
  reason: "too small",
  isTooSmall: true,
);

SparkExitQuote _quote({
  int? waitBlocks,
  List<SparkExitLeaf>? leaves,
  List<SparkExitSkippedLeaf> skipped = const [],
  String recoverableAmount = "0.0001 BTC",
  bool isRebuild = false,
}) => SparkExitQuote(
  isRebuild: isRebuild,
  destination: "bc1qdestination",
  recoverableAmount: recoverableAmount,
  recoverableValue: recoverableAmount.split(" ").first,
  feeAmount: "0.00001 BTC",
  failureMessage: null,
  leaves: leaves ?? [_leaf("leaf", 10000, waitBlocks: waitBlocks)],
  skipped: skipped,
);

/// A quote with pieces a merge would cut from 4 to 1: 8 + 4 + 3 + 1 = 16 sats.
SparkExitQuote _mergeableQuote() => _quote(
  leaves: [_leaf("a", 8), _leaf("b", 4)],
  skipped: [_tooSmall("c", 3), _tooSmall("d", 1)],
  recoverableAmount: "12 sats",
);

/// What the page asked for through its callbacks.
class _Calls {
  final continued = <({bool isRebuild, SparkExitController controller})>[];
  var withdrawals = 0;
}

Future<_Calls> _open(
  WidgetTester tester, {
  Future<SparkExitQuote> Function()? quoteExit,
  Future<bool> Function()? canReachSparkOperators,
  Future<bool> Function()? mergeLeaves,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  addTearDown(tester.view.resetPhysicalSize);

  final calls = _Calls();
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: Material(
        child: SparkExitInfoPage(
          feeRate: () => 2,
          quoteExit: (_, _, _) => quoteExit?.call() ?? Future.value(_quote()),
          mergeLeaves: mergeLeaves ?? () async => true,
          canReachSparkOperators: canReachSparkOperators ?? () async => false,
          onWithdraw: () => calls.withdrawals++,
          onContinue: ({required isRebuild, required controller}) =>
              calls.continued.add((isRebuild: isRebuild, controller: controller)),
          onClose: () {},
        ),
      ),
    ),
  );

  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }

  return calls;
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openLeafPreparation(WidgetTester tester) async {
  await _tapVisible(tester, find.text("Advanced Settings"));
  await _tapVisible(tester, find.text(_leafPreparation));
}

Future<void> _goBack(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
  await tester.pumpAndSettle();
}

bool _continueEnabled(WidgetTester tester) =>
    tester
        .widget<TextButton>(
          find.descendant(of: find.byKey(_continueKey), matching: find.byType(TextButton)),
        )
        .onPressed !=
    null;

void main() {
  setUpAll(() => S.current = const S());

  testWidgets("opens the exit when Spark can't be reached and warns of the wait", (tester) async {
    final calls = await _open(tester, quoteExit: () async => _quote(waitBlocks: 3300));

    expect(find.text("Your funds arrive in about 23 days at the earliest"), findsOneWidget);
    expect(find.byKey(_simulateOfflineKey), findsNothing);
    expect(_continueEnabled(tester), isTrue);

    await _tapVisible(tester, find.byKey(_continueKey));
    expect(calls.continued.single.isRebuild, isFalse);
  });

  testWidgets("holds the exit while it checks whether Spark answers", (tester) async {
    final reachable = Completer<bool>();
    await _open(tester, canReachSparkOperators: () => reachable.future, settle: false);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey("spark_exit_checking_operators_key")), findsOneWidget);
    expect(find.byKey(_continueKey), findsNothing);

    reachable.complete(false);
    await tester.pumpAndSettle();
    expect(_continueEnabled(tester), isTrue);
  });

  testWidgets("holds Continue until the quote says whether an exit is under way", (tester) async {
    final quote = Completer<SparkExitQuote>();
    await _open(tester, quoteExit: () => quote.future, settle: false);
    await tester.pump(const Duration(milliseconds: 500));

    expect(_continueEnabled(tester), isFalse);

    quote.complete(_quote());
    await tester.pumpAndSettle();
    expect(_continueEnabled(tester), isTrue);
  });

  testWidgets("sends the user to withdraw while Spark answers", (tester) async {
    final calls = await _open(tester, canReachSparkOperators: () async => true);

    expect(find.byKey(_onlineCardKey), findsOneWidget);
    expect(find.byKey(_continueKey), findsNothing);

    await tester.tap(find.byKey(_withdrawKey));
    expect(calls.withdrawals, 1);
    expect(calls.continued, isEmpty);
  });

  testWidgets("the offline toggle switches between the online and offline pages", (tester) async {
    final calls = await _open(tester, canReachSparkOperators: () async => true);

    await _tapVisible(tester, find.byKey(_simulateOfflineKey));
    expect(find.byKey(_onlineCardKey), findsNothing);
    expect(_continueEnabled(tester), isTrue);

    await _tapVisible(tester, find.byKey(_simulateOfflineKey));
    expect(find.byKey(_onlineCardKey), findsOneWidget);
    expect(find.byKey(_continueKey), findsNothing);

    await _tapVisible(tester, find.byKey(_simulateOfflineKey));
    await _tapVisible(tester, find.byKey(_continueKey));
    expect(calls.continued, hasLength(1));
  });

  testWidgets("leaf preparation needs Spark online", (tester) async {
    await _open(tester, quoteExit: () async => _mergeableQuote());
    await _openLeafPreparation(tester);

    expect(find.text(_needsOnline), findsOneWidget);
    expect(find.byKey(_mergeCardKey), findsNothing);
  });

  testWidgets("leaf preparation is off while simulating offline", (tester) async {
    await _open(
      tester,
      canReachSparkOperators: () async => true,
      quoteExit: () async => _mergeableQuote(),
    );
    await _tapVisible(tester, find.byKey(_simulateOfflineKey));
    await _openLeafPreparation(tester);

    expect(find.text(_needsOnline), findsOneWidget);
    expect(find.byKey(_mergeCardKey), findsNothing);
  });

  testWidgets("leaf preparation offers the merge with the pieces it would leave", (tester) async {
    var merges = 0;
    await _open(
      tester,
      canReachSparkOperators: () async => true,
      mergeLeaves: () async {
        merges++;
        return true;
      },
      quoteExit: () async => _mergeableQuote(),
    );
    await _openLeafPreparation(tester);

    expect(merges, 0);
    expect(find.byKey(_mergeCardKey), findsOneWidget);
    expect(find.textContaining("split into 4 pieces"), findsOneWidget);
    expect(find.textContaining("for 1 larger ones"), findsOneWidget);
  });

  testWidgets("hides the merge when it would not leave fewer pieces", (tester) async {
    await _open(
      tester,
      canReachSparkOperators: () async => true,
      quoteExit: () async => _quote(leaves: [_leaf("a", 8), _leaf("b", 4)]),
    );
    await _openLeafPreparation(tester);

    expect(find.byKey(_mergeCardKey), findsNothing);
  });

  testWidgets("compares the exit before and after merging", (tester) async {
    var merged = false;
    await _open(
      tester,
      canReachSparkOperators: () async => true,
      mergeLeaves: () async => merged = true,
      quoteExit: () async => merged
          ? _quote(leaves: [_leaf("m", 16, waitBlocks: 144)], recoverableAmount: "16 sats")
          : _mergeableQuote(),
    );
    await _openLeafPreparation(tester);

    await _tapVisible(tester, find.byKey(_mergeButtonKey));

    expect(find.byKey(const ValueKey("spark_exit_merge_comparison_key")), findsOneWidget);
    expect(find.text("12 sats"), findsOneWidget);
    expect(find.text("16 sats"), findsWidgets);
  });

  testWidgets("says when the merge fails", (tester) async {
    await _open(
      tester,
      canReachSparkOperators: () async => true,
      mergeLeaves: () async => false,
      quoteExit: () async => _mergeableQuote(),
    );
    await _openLeafPreparation(tester);

    await _tapVisible(tester, find.byKey(_mergeButtonKey));

    expect(find.byKey(const ValueKey("spark_exit_merge_failed_key")), findsOneWidget);
  });

  testWidgets("the leaves left ticked in preparation go on to the exit", (tester) async {
    final calls = await _open(
      tester,
      canReachSparkOperators: () async => true,
      quoteExit: () async => _quote(leaves: [_leaf("a", 8), _leaf("b", 4)]),
    );
    await _openLeafPreparation(tester);

    await _tapVisible(tester, find.byKey(const ValueKey("spark_exit_leaf_b_key")));
    await _goBack(tester);
    await _tapVisible(tester, find.byKey(_simulateOfflineKey));
    await _tapVisible(tester, find.byKey(_continueKey));

    expect(calls.continued.single.controller.selectedLeafIds, {"a"});
  });

  testWidgets("lets an exit already under way go on, with nothing to prepare", (tester) async {
    final calls = await _open(
      tester,
      canReachSparkOperators: () async => true,
      quoteExit: () async => _quote(isRebuild: true),
    );

    expect(find.byKey(_onlineCardKey), findsNothing);
    expect(find.text("Advanced Settings"), findsNothing);
    expect(find.byKey(_simulateOfflineKey), findsNothing);

    await _tapVisible(tester, find.byKey(_continueKey));
    expect(calls.continued.single.isRebuild, isTrue);
  });
}
