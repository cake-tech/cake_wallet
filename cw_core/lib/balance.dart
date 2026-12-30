import 'package:cw_core/amount/money.dart';

enum BalanceStatus { current, stale, unknown }

/// Balance Data class with all amounts in the lowest possible currency (e.g. satoshis or wei)
abstract class Balance {
  const Balance(
    this.available,
    this.unavailable, {
    this.secondAvailable,
    this.secondUnavailable,
    this.frozen,
    this.status = BalanceStatus.current,
  });

  final Money available;
  final Money unavailable;
  final BalanceStatus status;

  final Money? secondAvailable;
  final Money? secondUnavailable;

  final Money? frozen;

  bool get isUnknown => status == BalanceStatus.unknown;

  Money get total => available + unavailable;
}
