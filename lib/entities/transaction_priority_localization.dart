import "package:cake_wallet/generated/i18n.dart";
import "package:cw_core/transaction_priority.dart";

// Priority titles come from the cw_* packages, which cannot import the app
// localizations, so they are mapped to localized strings here by title.
String localizedTransactionPriorityTitle(S strings, TransactionPriority priority) =>
    switch (priority.title) {
      "Slow" => strings.transaction_priority_slow,
      "Medium" => strings.transaction_priority_medium,
      "Fast" => strings.transaction_priority_fast,
      "Fastest" => strings.transaction_priority_fastest,
      "Automatic" => strings.automatic,
      "Custom" => strings.custom,
      _ => priority.title,
    };

// Localizes an already composed label ("Slow ~24hrs+ (2 sat/byte)") by
// replacing only the title prefix, preserving the exact suffix and rate.
String localizedTransactionPriorityLabel(
        S strings, TransactionPriority priority, String label) =>
    label.startsWith(priority.title)
        ? localizedTransactionPriorityTitle(strings, priority) +
            label.substring(priority.title.length)
        : label;
