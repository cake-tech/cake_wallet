import "package:cake_wallet/entities/preferences_key.dart";
import "package:cw_core/transaction_info.dart";
import "package:shared_preferences/shared_preferences.dart";

/// Picks the transactions background sync still has to notify about.
class BackgroundSyncTransactionQueue {
  const BackgroundSyncTransactionQueue({required this.preferences, required this.walletName});

  final SharedPreferences preferences;
  final String walletName;

  /// Saves its place before each transaction, so an interrupted sync never notifies twice.
  Stream<TransactionInfo> take(Iterable<TransactionInfo> transactions) async* {
    final triggerKey = PreferencesKey.backgroundSyncLastTrigger(walletName);
    final pendingKey = PreferencesKey.backgroundSyncPendingTransactions(walletName);
    final sorted = transactions.toList()..sort((a, b) => a.date.compareTo(b.date));

    for (final tx in sorted) {
      final storedTrigger = preferences.getString(triggerKey);
      final lastTrigger = storedTrigger != null ? DateTime.parse(storedTrigger) : DateTime.now();
      final pendingIds = preferences.getStringList(pendingKey) ?? const <String>[];
      final wasPending = pendingIds.contains(tx.id);
      final isNew = !tx.date.isBefore(lastTrigger);

      if (!isNew && !wasPending) {
        continue;
      }

      if (tx.isAmountPending) {
        // Newer transactions move the trigger past this one, so it's remembered by id.
        if (!wasPending) {
          await preferences.setStringList(pendingKey, [...pendingIds, tx.id]);
        }
        continue;
      }

      if (isNew) {
        await preferences.setString(
          triggerKey,
          tx.date.add(const Duration(minutes: 1)).toIso8601String(),
        );
      }
      if (wasPending) {
        await preferences.setStringList(pendingKey, pendingIds.where((id) => id != tx.id).toList());
      }

      yield tx;
    }
  }
}
