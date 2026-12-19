import "dart:async";

import "package:cw_core/balance.dart";
import "package:cw_core/history_fetch_schedule.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";

mixin PeriodicUpdates<
  BalanceType extends Balance,
  HistoryType extends TransactionHistoryBase,
  TransactionType extends TransactionInfo
>
    on WalletBase<BalanceType, HistoryType, TransactionType> {
  Timer? _updateTimer;

  bool _isUpdatesPaused = false;

  Duration get updateInterval;

  HistoryFetchSchedule get historyFetchSchedule;

  void startUpdateTimer() {
    stopUpdateTimer();

    if (_isUpdatesPaused) {
      return;
    }

    _updateTimer = Timer.periodic(
      updateInterval,
      (_) => unawaited(_updateBalanceAndHistoryIfDue()),
    );
  }

  void stopUpdateTimer() => _updateTimer?.cancel();

  Future<void> _updateBalanceAndHistoryIfDue() async {
    try {
      await updateBalance();
    } catch (e) {
      printV("Error updating balance: $e");
    }

    try {
      if (historyFetchSchedule.isFetchDue(balance)) {
        await updateTransactionsHistory();
      }
    } catch (e) {
      printV("Error updating transactions: $e");
    }
  }

  @override
  void pauseUpdates() {
    _isUpdatesPaused = true;
    stopUpdateTimer();
  }

  @override
  Future<void> resumeUpdates() async {
    if (!_isUpdatesPaused) {
      return;
    }

    _isUpdatesPaused = false;
    startUpdateTimer();
    await _updateBalanceAndHistoryIfDue();
  }
}
