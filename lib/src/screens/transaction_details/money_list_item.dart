import "package:cake_wallet/src/screens/transaction_details/transaction_details_list_item.dart";
import "package:cw_core/amount/money.dart";

class MoneyListItem extends TransactionDetailsListItem {
  MoneyListItem({
    required super.title,
    required this.amount,
    super.key,
  }) : super(value: amount.toStringWithSymbol());

  final Money amount;
}
