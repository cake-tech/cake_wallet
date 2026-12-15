import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/view_model/dashboard/action_list_item.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/payjoin_session.dart';
import 'package:cw_core/transaction_info.dart';

class PayjoinTransactionListItem extends ActionListItem {
  PayjoinTransactionListItem({
    required this.sessionId,
    required this.session,
    required super.key,
  });

  final String sessionId;
  final PayjoinSession session;
  TransactionInfo? transaction;

  @override
  DateTime get date => session.inProgressSince!;

  /// A receiver session completed on resume (from its Monitor state) can have
  /// amount 0; fall back to the amount derived from the actual transaction.
  Money get amount {
    final sessionAmount = session.amount;
    final tx = transaction;
    if (sessionAmount.isZero && tx != null) return tx.amount;
    return sessionAmount;
  }

  String get status {
    switch (session.status) {
      case 'success':
        if (transaction?.isPending == false) return S.current.successful;
        return S.current.payjoin_request_awaiting_tx;
      case 'inProgress':
        return S.current.payjoin_request_in_progress;
      case 'unrecoverable':
        return S.current.error;
      default:
        return session.status;
    }
  }
}
