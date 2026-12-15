import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/alert_with_one_action.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:flutter/material.dart";

Future<void> showNetworkCreationError(BuildContext context, String message) =>
    showPopUp<void>(
      context: context,
      builder: (dialogContext) => AlertWithOneAction(
        alertTitle: S.of(dialogContext).error,
        alertContent: message,
        buttonText: S.of(dialogContext).ok,
        buttonAction: Navigator.of(dialogContext).pop,
      ),
    );