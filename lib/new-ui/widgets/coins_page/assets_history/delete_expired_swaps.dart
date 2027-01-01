import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import "package:cake_wallet/src/widgets/base_alert_dialog.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/utils/show_bar.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:flutter/material.dart";
import "package:sqflite/sqflite.dart";

Future<bool> confirmDeleteExpiredSwaps(
  BuildContext context, {
  required AppStore appStore,
  required Set<String> tradeIds,
  required String title,
}) async {
  final wallet = appStore.wallet;
  if (wallet == null || wallet.id.isEmpty || tradeIds.isEmpty) {
    return false;
  }

  final walletId = wallet.id;
  final selected = Set<String>.unmodifiable(tradeIds);
  final confirmed = await showPopUp<bool>(
    context: context,
    useSafeArea: true,
    builder: (ctx) => AlertWithTwoActions(
      alertTitle: "$title (${selected.length})",
      alertContent: S.of(ctx).delete_expired_swaps_confirm(wallet.name),
      leftButtonText: S.of(ctx).cancel,
      rightButtonText: S.of(ctx).delete,
      rightAlertButtonStyle: AlertButtonStyle.error(ctx),
      actionLeftButton: () => Navigator.of(ctx).pop(false),
      actionRightButton: () => Navigator.of(ctx).pop(true),
      alertRightActionButtonKey: const ValueKey("confirm_delete_expired_swaps_key"),
    ),
  );
  if (confirmed != true || !context.mounted || appStore.wallet?.id != walletId) {
    return false;
  }

  try {
    await Trade.deleteExpired(walletId: walletId, tradeIds: selected);
    return true;
  } catch (error) {
    if (error is! StateError && error is! DatabaseException) {
      rethrow;
    }
    if (context.mounted) {
      await showBar<void>(
        context,
        S.of(context).please_try_again_later,
        titleText: S.of(context).error,
      );
    }
    return false;
  }
}
