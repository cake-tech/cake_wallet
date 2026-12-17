import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:flutter/material.dart";

Future<bool> confirmNewAddressPastGap(BuildContext context) async {
  final isAccepted = await showPopUp<bool>(
    context: context,
    builder: (dialogContext) => AlertWithTwoActions(
      alertTitle: S.of(dialogContext).warning,
      alertContent: S.of(dialogContext).rotate_address_gap_warning,
      leftButtonText: S.of(dialogContext).cancel,
      rightButtonText: S.of(dialogContext).continue_text,
      actionLeftButton: () => Navigator.of(dialogContext).pop(false),
      actionRightButton: () => Navigator.of(dialogContext).pop(true),
    ),
  );
  return isAccepted ?? false;
}
