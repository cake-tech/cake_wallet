import "package:cake_wallet/entities/spark_exit_choice.dart";
import "package:cake_wallet/entities/spark_exit_quote.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/spark_exit/spark_exit_page.dart";
import "package:cake_wallet/new-ui/viewmodels/spark_exit/spark_exit_controller.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

const _continueKey = ValueKey("spark_unilateral_exit_continue_button_key");
const _acknowledgeKey = ValueKey("spark_exit_wait_acknowledge_key");
const _addressKey = ValueKey("spark_exit_address_input_key");
const _amountKey = ValueKey("spark_exit_amount_input_key");

SparkExitLeaf _leaf(String id, int valueSat, {int? waitBlocks}) => SparkExitLeaf(
  id: id,
  amount: "$valueSat sats",
  valueSat: valueSat,
  isCooperative: false,
  waitBlocks: waitBlocks,
);

SparkExitQuote _quote({
  int? waitBlocks,
  List<SparkExitLeaf>? leaves,
  List<SparkExitSkippedLeaf> skipped = const [],
  String recoverableAmount = "0.0001 BTC",
  String destination = "bc1qchosen",
  bool isRebuild = false,
}) => SparkExitQuote(
  isRebuild: isRebuild,
  destination: destination,
  recoverableAmount: recoverableAmount,
  recoverableValue: recoverableAmount.split(" ").first,
  feeAmount: "0.00001 BTC",
  failureMessage: null,
  leaves: leaves ?? [_leaf("leaf", 10000, waitBlocks: waitBlocks)],
  skipped: skipped,
);

/// Opens the page on an exit prepared as [prepare] leaves it, as the first page hands it on.
Future<SparkExitController> _open(
  WidgetTester tester, {
  required List<SparkExitChoice> choices,
  String? destination = "bc1qchosen",
  Future<SparkExitQuote> Function(int feeRate)? quoteExit,
  int Function()? feeRate,
  Future<void> Function()? pickFeeRate,
  void Function(List<String>? leafIds, String? destination)? onQuoted,
  Future<void> Function(SparkExitController controller)? prepare,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  addTearDown(tester.view.resetPhysicalSize);

  final controller = SparkExitController(
    feeRate: feeRate ?? () => 2,
    quoteExit: (feeRate, leafIds, destination) {
      onQuoted?.call(leafIds, destination);
      return quoteExit?.call(feeRate) ?? Future.value(_quote());
    },
    mergeLeaves: () async => true,
  );
  addTearDown(controller.dispose);
  await prepare?.call(controller);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: Material(
        child: SparkExitPage(
          controller: controller,
          destination: destination,
          currencySymbol: "BTC",
          pickFeeRate: (_) => pickFeeRate?.call() ?? Future.value(),
          onConfirmed: choices.add,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return controller;
}

Future<void> _openAdvancedSettings(WidgetTester tester) async {
  await tester.tap(find.text("Advanced Settings"));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool _continueEnabled(WidgetTester tester) =>
    tester
        .widget<TextButton>(
          find.descendant(of: find.byKey(_continueKey), matching: find.byType(TextButton)),
        )
        .onPressed !=
    null;

TextField _field(WidgetTester tester, Key key) => tester.widget<TextField>(
  find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
);

void main() {
  setUpAll(() => S.current = const S());

  testWidgets("shows the destination and the amount that can leave, neither editable", (
    tester,
  ) async {
    await _open(tester, choices: []);

    expect(_field(tester, _addressKey).controller!.text, "bc1qchosen");
    expect(_field(tester, _addressKey).enabled, isFalse);
    expect(_field(tester, _amountKey).controller!.text, "0.0001");
    expect(_field(tester, _amountKey).enabled, isFalse);
  });

  testWidgets("an exit under way shows the address it already sends to", (tester) async {
    await _open(
      tester,
      choices: [],
      destination: null,
      quoteExit: (_) async => _quote(isRebuild: true, destination: "bc1qongoing"),
    );

    expect(_field(tester, _addressKey).controller!.text, "bc1qongoing");
  });

  testWidgets("holds Continue until the wait is acknowledged, then hands back the choice", (
    tester,
  ) async {
    final choices = <SparkExitChoice>[];
    await _open(tester, choices: choices, quoteExit: (_) async => _quote(waitBlocks: 3300));

    expect(find.text("Your funds arrive in about 23 days at the earliest"), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);

    await _tapVisible(tester, find.byKey(_acknowledgeKey));
    expect(_continueEnabled(tester), isTrue);

    await _tapVisible(tester, find.byKey(_continueKey));
    expect(choices.single.destination, "bc1qchosen");
    expect(choices.single.feeRate, 2);
    expect(choices.single.leafIds, isNull);
  });

  testWidgets("without a quoted wait it warns of the protocol's bound", (tester) async {
    await _open(tester, choices: []);

    expect(find.text("This exit takes days to weeks"), findsOneWidget);
    expect(find.byKey(_acknowledgeKey), findsNothing);
    expect(_continueEnabled(tester), isTrue);
  });

  testWidgets("quotes again at the rate picked in the fee picker", (tester) async {
    var rate = 2;
    final quotedRates = <int>[];
    await _open(
      tester,
      choices: [],
      feeRate: () => rate,
      pickFeeRate: () async => rate = 7,
      quoteExit: (feeRate) async {
        quotedRates.add(feeRate);
        return _quote();
      },
    );
    await _openAdvancedSettings(tester);

    await _tapVisible(tester, find.text("Fees"));
    expect(quotedRates, [2, 7]);
    expect(find.text("~0.00001 BTC (7 sat/vB)"), findsOneWidget);
  });

  testWidgets("quotes the exit to the address chosen before it", (tester) async {
    final destinations = <String?>[];
    await _open(tester, choices: [], onQuoted: (_, destination) => destinations.add(destination));

    expect(destinations, ["bc1qchosen"]);
  });

  testWidgets("exits the leaves prepared on the first page, with none to manage here", (
    tester,
  ) async {
    final choices = <SparkExitChoice>[];
    final quotedLeaves = <List<String>?>[];
    await _open(
      tester,
      choices: choices,
      quoteExit: (_) async => _quote(leaves: [_leaf("a", 8), _leaf("b", 4)]),
      onQuoted: (leafIds, _) => quotedLeaves.add(leafIds),
      prepare: (controller) async {
        controller.requote();
        await tester.pump();
        controller.toggleLeaf("b");
      },
    );
    await _openAdvancedSettings(tester);

    expect(find.textContaining("Leaf"), findsNothing);
    expect(quotedLeaves.last, ["a"]);

    await _tapVisible(tester, find.byKey(_continueKey));
    expect(choices.single.leafIds, ["a"]);
  });
}
