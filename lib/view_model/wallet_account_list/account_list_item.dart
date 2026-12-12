import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";

class AccountListItem {
  AccountListItem({
    required this.label,
    required this.id,
    required this.balance,
    this.balances = const {},
    this.isSelected = false,
  });

  final String label;
  final int id;
  final bool isSelected;
  final Money balance;
  final Map<CryptoCurrency, Balance> balances;

  bool get isFunded =>
      balance.sign > 0 || balances.values.any((balance) => balance.total.sign > 0);
}
