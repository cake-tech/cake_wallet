import "package:cake_wallet/core/execution_state.dart";
import "package:cake_wallet/new-ui/pages/send_page.dart";
import "package:cake_wallet/new-ui/widgets/confirm_swiper.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/send_page/fiat_amount_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_confirm_bottom_widget.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_confirm_sheet.dart";
import "package:cake_wallet/src/screens/contact/contact_list_page.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

import "../core/base_robot.dart";
import "../core/test_config.dart";

class NewSendPageRobot extends BaseRobot {
  NewSendPageRobot(super.tester);

  @override
  Future<void> isDisplayed() async {
    await pumpUntilFound(find.byType(NewSendPage));
  }

  Future<void> enterAddress(String address) async {
    await _enterTextInInput("send_page_address_input_key", address);
  }

  Future<void> enterAmount(String amount) async {
    await _enterTextInInput("send_page_amount_input_key", amount);
  }

  Future<void> tapAllButton() async {
    final bar = find.descendant(of: find.byType(NewSendPage), matching: find.byType(FiatAmountBar));
    final maxChip = find.descendant(
      of: find.descendant(of: bar, matching: find.byType(InkWell)),
      matching: find.byType(MoneyText),
    );
    await tapWhenVisible(maxChip);

    final selected = await pumpUntil(
      () => _model()?.outputs.any((output) => output.sendAll) ?? false,
    );

    expect(
      selected,
      true,
      reason: "Tapping the max chip did not switch the send output to sendAll",
    );

    await settle(max: const Duration(seconds: 2));
  }

  void confirmSendAllAmountValid() {
    final model = _model();
    final tx = model?.pendingTransaction;

    expect(tx, isNotNull, reason: "Send-all confirm sheet opened without a pendingTransaction");
    expect(tx!.amount.sign > 0, true, reason: "Send-all built a non-positive amount: ${tx.amount}");
    expect(tx.fee.sign >= 0, true, reason: "Send-all built a negative fee: ${tx.fee}");

    final balance = model!.wallet.balance[model.selectedCryptoCurrency];
    if (balance != null && tx.amount.currency == balance.available.currency) {
      var ceiling = balance.total;
      if (balance.secondAvailable != null &&
          balance.secondAvailable!.currency == ceiling.currency) {
        ceiling = ceiling + balance.secondAvailable!;
      }
      if (balance.secondUnavailable != null &&
          balance.secondUnavailable!.currency == ceiling.currency) {
        ceiling = ceiling + balance.secondUnavailable!;
      }
      if (ceiling.sign > 0) {
        expect(
          tx.amount <= ceiling,
          true,
          reason: "Send-all amount exceeds wallet balance: ${tx.amount} > $ceiling",
        );
        if (tx.fee.currency == ceiling.currency &&
            model.wallet.type != WalletType.solana &&
            model.wallet.type != WalletType.tron) {
          expect(
            tx.amount + tx.fee <= ceiling,
            true,
            reason: "Send-all exceeds wallet balance: ${tx.amount} + ${tx.fee} > $ceiling",
          );
        }
      }
    }
  }

  String enteredAddress() => _textInInput("send_page_address_input_key");

  Future<void> pickContactFromAddressBook(String contactName) async {
    await tapByKey("send_page_address_book_button_key");

    final contactsTab = find.descendant(
      of: find.byType(ContactListPage),
      matching: find.byKey(const ValueKey("pill_segmented_control_1_key")),
    );

    await pumpUntilFound(contactsTab);

    await tester.tap(contactsTab);

    await settle();

    final contactFinder = find.byKey(ValueKey(contactName));

    await pumpUntilFound(contactFinder);

    await tester.tap(contactFinder.first);

    await pumpUntilGone(contactFinder);
  }

  Future<void> tapSendButton() async {
    await tapByKey("send_page_send_button_key");
  }

  Future<void> tapSendButtonWhenReady({Duration timeout = TestConfig.walletSyncBudget}) async {
    final ready = await pumpUntil(() => _model()?.isReadyForSend ?? false, timeout: timeout);

    expect(
      ready,
      true,
      reason: "The wallet never became ready to send within ${timeout.inMinutes}m, "
          "so the send button stayed disabled",
    );

    await tapSendButton();
  }

  bool get isSendFlowOpen =>
      tester.any(find.byType(NewSendPage)) || tester.any(find.byType(SendConfirmSheet));

  Future<void> swipeToConfirm({Duration timeout = const Duration(seconds: 90)}) async {
    final finder = find.byKey(const ValueKey("send_page_confirm_swiper_key"));

    await pumpUntilFound(finder, timeout: timeout);

    await settle(max: const Duration(seconds: 2));

    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    await tester.drag(finder.first, Offset(width, 0));

    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> confirmSendButtonReplacesSwiper() async {
    final swiper = find.byKey(const ValueKey("send_page_confirm_swiper_key"));

    await pumpUntilFound(swiper);

    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await settle(max: const Duration(seconds: 2));

    final button = find.descendant(of: swiper, matching: find.byType(NewPrimaryButton));

    expect(
      tester.any(button),
      true,
      reason: "Accessible navigation is on but the sheet still only offers the swiper",
    );

    expect(
      tester.widget<NewPrimaryButton>(button.first).onPressed,
      isNotNull,
      reason: "The send button a screen reader gets is disabled",
    );
  }

  Future<void> confirmTransactionBuilt({Duration timeout = const Duration(minutes: 3)}) async {
    await pumpUntil(
      () => tester.any(find.byType(ConfirmSwiper)) || _model()?.state is FailureState,
      timeout: timeout,
    );

    if (tester.any(find.byType(ConfirmSwiper))) {
      return;
    }

    fail("No confirm sheet after ${timeout.inSeconds}s. ${_describeSendState()}");
  }

  Future<void> confirmTransactionCommitted({
    Duration timeout = const Duration(minutes: 3),
  }) async {
    await pumpUntilFound(find.byType(TransactionCommittedScreenActionButton), timeout: timeout);
  }

  Future<void> expectNoTransactionBuilt({
    Duration window = const Duration(seconds: 15),
  }) async {
    final offered = await pumpUntil(
      () => tester.any(find.byType(ConfirmSwiper)),
      timeout: window,
    );

    expect(
      offered,
      false,
      reason:
          "The send screen showed the swiper, wanting to broadcast a transaction it should have refused",
    );
  }

  SendViewModel? _model() {
    final sheet = find.byType(SendConfirmSheet);

    if (tester.any(sheet)) {
      return tester.widget<SendConfirmSheet>(sheet.first).sendViewModel;
    }

    final page = find.byType(NewSendPage);

    if (tester.any(page)) {
      return tester.widget<NewSendPage>(page.first).sendViewModel;
    }

    return null;
  }

  String _describeSendState() {
    final model = _model();

    final available = model?.wallet.balance.values
        .map((balance) => balance.available)
        .where((amount) => amount.sign > 0)
        .join(", ");

    final errorFinder = find.byType(TransactionErrorActions);
    final error = tester.any(errorFinder)
        ? tester.widget<TransactionErrorActions>(errorFinder.first).errorText
        : model?.state is FailureState
            ? (model!.state as FailureState).error
            : null;

    return "state=${model?.state.runtimeType}, "
        "wallet holds ${available == null || available.isEmpty ? "nothing" : available}"
        "${error == null ? "" : ", the chain said: $error"}";
  }

  String _textInInput(String inputKey) {
    final inputFinder = find.byKey(ValueKey(inputKey));

    if (!tester.any(inputFinder)) {
      return "unknown";
    }

    final field = find.descendant(of: inputFinder, matching: find.byType(EditableText));

    return tester.widget<EditableText>(field.first).controller.text;
  }

  Future<void> _enterTextInInput(String inputKey, String text) async {
    final inputFinder = find.byKey(ValueKey(inputKey));

    await pumpUntilFound(inputFinder);

    final fieldFinder = find.descendant(of: inputFinder, matching: find.byType(EditableText));

    await tester.enterText(fieldFinder.first, text);

    await tester.pump(const Duration(milliseconds: 300));
  }
}
