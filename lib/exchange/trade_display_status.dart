import "package:cake_wallet/generated/i18n.dart";
import "package:flutter/material.dart";

Color _primary(BuildContext context) => Theme.of(context).colorScheme.primary;

Color _error(BuildContext context) => Theme.of(context).colorScheme.error;

Color _green(BuildContext context) => const Color(0xFF55CD74);

String _waitingForConfirmation(S strings) => strings.waiting_for_confirmation;

String _waitingForDeposit(S strings) => strings.waiting_for_deposit;

String _sending(S strings) => strings.send_sending;

enum TradeDisplayStatus {
  waitingForDeposit(
    text: _waitingForDeposit,
    stepNumber: 0,
    iconPath: "assets/new-ui/trade_state_steps/waiting_deposit.svg",
  ),
  waitingForConfirmation(
    text: _waitingForConfirmation,
    stepNumber: 1,
    iconPath: "assets/new-ui/trade_state_steps/waiting_confirmation.svg",
  ),
  sending(text: _sending, stepNumber: 2, iconPath: "assets/new-ui/trade_state_steps/sending.svg"),
  done(stepNumber: 3, stepColor: _green, iconPath: "assets/new-ui/trade_state_steps/done.svg"),
  failed(stepColor: _error, showOnBar: false, iconPath: "assets/new-ui/trade_state_steps/fail.svg");

  const TradeDisplayStatus({
    required this.iconPath,
    this.stepNumber,
    this.stepColor = _primary,
    this.showOnBar = true,
    this.text,
  });

  final int? stepNumber;
  final Color Function(BuildContext) stepColor;
  final String Function(S)? text;
  final String iconPath;
  final bool showOnBar;
}
