import 'package:cake_wallet/ask_cake/ask_cake_rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AskCakeBlock parses multi-word swap tokens cleanly', () {
    const reply = '2 swaps for all time, newest first:\n'
        '- 2026-11-19 150 USDT (ERC20) -> 0.93 XMR via Exolix (confirming) swap ID: EX99\n'
        '- 2026-11-18 1.0 BTC -> 1000 USDT (TRC20) via Trocador (failed) swap ID: TR88';
    final blocks = AskCakeBlock.parse(reply);
    final rowBlock = blocks.firstWhere((b) => b.rows.isNotEmpty);
    expect(rowBlock.rows, hasLength(2));
    expect(rowBlock.rows[0].amount, '150 USDT (ERC20) → 0.93 XMR');
    expect(rowBlock.rows[0].status, 'confirming');
    expect(rowBlock.rows[0].swapId, 'EX99');
    expect(rowBlock.rows[1].amount, '1.0 BTC → 1000 USDT (TRC20)');
    expect(rowBlock.rows[1].status, 'failed');
  });

  testWidgets('AskCakeRowsCard renders confirming swaps without error color and failed swaps with error color',
      (tester) async {
    const errorColor = Color(0xFFD32F2F);
    const tertiaryColor = Color(0xFFFFA000);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: const ColorScheme.light(error: errorColor, tertiary: tertiaryColor),
        ),
        home: const Scaffold(
          body: AskCakeRowsCard(
            rows: [
              AskCakeRow.swap(
                  date: '2026-11-19', amount: '1 BTC → 15 LTC', provider: 'Exolix', status: 'confirming', swapId: 'EX1'),
              AskCakeRow.swap(
                  date: '2026-11-18', amount: '1 BTC → 15 LTC', provider: 'Exolix', status: 'failed', swapId: 'EX2'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('1 BTC → 15 LTC'), findsNWidgets(2));
    expect(find.text('confirming'), findsOneWidget);
    expect(find.text('failed'), findsOneWidget);
    final confirmingText = tester.widget<Text>(find.text('confirming'));
    final failedText = tester.widget<Text>(find.text('failed'));
    expect(confirmingText.style?.color, tertiaryColor);
    expect(failedText.style?.color, errorColor);
  });
}
