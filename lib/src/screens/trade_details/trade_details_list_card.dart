import 'package:cake_wallet/src/screens/transaction_details/standart_list_item.dart';
import 'package:flutter/cupertino.dart';

class TradeDetailsListCardItem extends StandartListItem {
  TradeDetailsListCardItem(
      {required this.id,
      required this.createdAt,
      required this.pair,
      required this.onTap,
      this.extraId})
      : super(title: '', value: '');

  final String id;
  final String createdAt;
  final String pair;
  final String? extraId;
  final void Function(BuildContext) onTap;

  static String formatAsText<T>(T value) => value?.toString() ?? '';
}
