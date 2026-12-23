import "package:cake_wallet/view_model/dashboard/action_list_item.dart";
import "package:cake_wallet/view_model/dashboard/date_section_item.dart";
import "package:cake_wallet/view_model/dashboard/transaction_list_item.dart";
import "package:flutter/foundation.dart";

enum _DateBucket { recent, last7Days, last30Days, byMonth }

String _tieBreaker(ActionListItem item) =>
    item is TransactionListItem ? item.transaction.id : item.key.toString();

List<ActionListItem> formattedItemsList(List<ActionListItem> items) {
  final formattedList = <ActionListItem>[];
  items.sort((a, b) {
    final dateCompare = b.date.compareTo(a.date);
    if (dateCompare != 0) {
      return dateCompare;
    }
    // Keys hold the row index, so sorting by them would move same-time rows around.
    return _tieBreaker(a).compareTo(_tieBreaker(b));
  });

  final now = DateTime.now();
  final todayTreshold = DateTime(now.year, now.month, now.day);
  final last7daysThreshold = now.subtract(const Duration(days: 7));
  final last30daysThreshold = now.subtract(const Duration(days: 30));

  _DateBucket? lastBucket;
  DateTime? lastMonthDate;

  for (final transaction in items) {
    final date = transaction.date;

    final bucket = date.isAfter(todayTreshold)
        ? _DateBucket.recent
        : date.isAfter(last7daysThreshold)
            ? _DateBucket.last7Days
            : date.isAfter(last30daysThreshold)
                ? _DateBucket.last30Days
                : _DateBucket.byMonth;

    switch (bucket) {
      case _DateBucket.recent:
        if (lastBucket != _DateBucket.recent) {
          formattedList.add(
            TodayTransactionItem(
              date,
              key: const ValueKey("today_section_item_key"),
            ),
          );
        }
        break;
      case _DateBucket.last7Days:
        if (lastBucket != _DateBucket.last7Days) {
          formattedList.add(
            Last7daysTransactionItem(
              date,
              key: const ValueKey("last_7_days_section_item_key"),
            ),
          );
        }
        break;
      case _DateBucket.last30Days:
        if (lastBucket != _DateBucket.last30Days) {
          formattedList.add(
            Last30daysTransactionItem(
              date,
              key: const ValueKey("last_30_days_section_item_key"),
            ),
          );
        }
        break;
      case _DateBucket.byMonth:
        final isNewMonth = lastMonthDate == null ||
            lastMonthDate.year != date.year ||
            lastMonthDate.month != date.month;
        if (isNewMonth) {
          lastMonthDate = date;
          formattedList.add(
            DateSectionItem(
              date,
              key: ValueKey("date_section_item_${date.year}_${date.month}_key"),
            ),
          );
        }
        break;
    }

    lastBucket = bucket;
    formattedList.add(transaction);
  }

  return formattedList;
}
