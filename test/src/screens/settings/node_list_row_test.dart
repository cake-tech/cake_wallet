import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/nodes/widgets/node_list_row.dart";
import "package:cw_core/node.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter/semantics.dart";
import "package:flutter_test/flutter_test.dart";

import "../../../utils/semantics_helpers.dart";

void main() {
  for (final label in [null, "Home node"]) {
    testWidgets("a node ${label == null ? "without" : "with"} a name reads as a row and a button",
        (tester) async {
      final handle = tester.ensureSemantics();
      final node = Node(uri: "node.example.com:18081", type: WalletType.monero, label: label);
      var rowTaps = 0;
      RouteSettings? openedPage;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: localizationDelegates,
          supportedLocales: S.delegate.supportedLocales,
          onGenerateRoute: (settings) {
            openedPage = settings;
            return MaterialPageRoute<void>(builder: (_) => const SizedBox());
          },
          home: Scaffold(
            body: NodeListRow(
              node: node,
              isSelected: false,
              isPow: false,
              onTap: () => rowTaps++,
              onEditComplete: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final [row, edit] = screenReaderStops(tester);
      expect(row.label, contains("node.example.com:18081"));
      expect(edit, isSemantics(label: "Edit Node", isButton: true, hasTapAction: true));

      tester.semantics.performAction(find.semantics.byLabel("Edit Node"), SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(openedPage?.name, Routes.newNode);
      expect((openedPage?.arguments as Map?)?["editingNode"], node);
      expect(rowTaps, 0);
      handle.dispose();
    });
  }
}
