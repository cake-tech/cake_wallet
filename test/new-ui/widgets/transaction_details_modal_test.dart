import "package:cake_wallet/entities/fiat_value_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/transaction_details_modal.dart";
import "package:cake_wallet/src/screens/transaction_details/standart_list_item.dart";
import "package:cake_wallet/view_model/transaction_details_view_model.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_info.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

import "../../utils/semantics_helpers.dart";

class _MockTransactionDetailsViewModel extends Mock implements TransactionDetailsViewModel {}

class _Transaction extends TransactionInfo {
  _Transaction() {
    isPending = false;
  }
}

void main() {
  late _MockTransactionDetailsViewModel viewModel;

  setUp(() {
    viewModel = _MockTransactionDetailsViewModel();
    when(() => viewModel.items).thenReturn([]);
    when(() => viewModel.note).thenReturn("");
    when(() => viewModel.transactionAsset).thenReturn(CryptoCurrency.btc);
    when(() => viewModel.transactionInfo).thenReturn(_Transaction());
    when(() => viewModel.transactionDirection).thenReturn(TransactionDirection.outgoing);
    when(() => viewModel.fiatValueMode).thenReturn(FiatValueMode.historical);
    when(() => viewModel.fiatAmount(FiatValueMode.historical)).thenReturn(null);
    when(() => viewModel.fiatAmount(FiatValueMode.current)).thenReturn(null);
    when(() => viewModel.formattedTitle).thenReturn("Sent");
    when(() => viewModel.formattedStatus).thenReturn("");
    when(() => viewModel.transactionAmount).thenReturn("0.001 BTC");
    when(() => viewModel.transactionCopyAmount).thenReturn("0.001");
    when(() => viewModel.explorerDescription).thenReturn("View on explorer");
    when(() => viewModel.canReplaceByFee).thenReturn(false);
    when(() => viewModel.rawTransaction).thenReturn(null);
  });

  Future<void> pumpModal(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(body: TransactionDetailsModal(transactionDetailsViewModel: viewModel)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets("detail rows publish only their static model keys as identifiers", (tester) async {
    final handle = tester.ensureSemantics();
    when(() => viewModel.items).thenReturn([
      StandartListItem(
        title: "Transaction ID",
        value: "e0007f02252bf58b591ec3251790690d6db5c38889990f1d4f7b43d1ffebc163",
        key: const ValueKey("standard_list_item_transaction_details_id_key"),
      ),
      StandartListItem(
        title: "Recipient address",
        value: "bc1q70vr0t3yrnztt3sd68sradq4elkd9pa2m9yl82",
        key: const ValueKey("standard_list_item_transaction_details_recipient_address_key"),
      ),
      StandartListItem(title: "Date", value: "2026-10-08"),
    ]);

    await pumpModal(tester);

    for (final id in [
      "standard_list_item_transaction_details_id_key",
      "standard_list_item_transaction_details_recipient_address_key",
    ]) {
      expect(platformNodesWithId(tester, id), hasLength(1), reason: id);
      expect(find.byKey(ValueKey(id)), findsOneWidget);
    }
    expect(find.bySemanticsIdentifier(RegExp("Date|2026|bc1q|e0007f")), findsNothing);
    handle.dispose();
  });

  testWidgets("shows the value of the other time under its own name", (tester) async {
    when(() => viewModel.fiatAmount(FiatValueMode.historical)).thenReturn("USD 40.00");
    when(() => viewModel.fiatAmount(FiatValueMode.current)).thenReturn("USD 60.00");
    when(() => viewModel.currentPriceDescription).thenReturn("18 Dec 2026 (1 BTC = USD 60,000.00)");
    final otherValue = find.byKey(const ValueKey("fiat value"));

    await pumpModal(tester);

    expect(find.text("USD 40.00"), findsOneWidget);
    expect(find.descendant(of: otherValue, matching: find.text("USD 60.00")), findsOneWidget);
    expect(
      find.descendant(of: otherValue, matching: find.text(S.current.current_fiat_value)),
      findsOneWidget,
    );

    when(() => viewModel.fiatValueMode).thenReturn(FiatValueMode.current);
    await pumpModal(tester);

    expect(find.text("USD 60.00"), findsOneWidget);
    expect(find.descendant(of: otherValue, matching: find.text("USD 40.00")), findsOneWidget);
    expect(
      find.descendant(of: otherValue, matching: find.text(S.current.historical_value)),
      findsOneWidget,
    );
  });
}
