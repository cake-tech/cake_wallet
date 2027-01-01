import 'package:cake_wallet/exchange/trade.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/view_model/dashboard/trade_list_item.dart';
import 'package:flutter/foundation.dart';
import 'package:mobx/mobx.dart';
import "package:rxdart/rxdart.dart";

part 'trades_store.g.dart';

class TradesStore = TradesStoreBase with _$TradesStore;

abstract class TradesStoreBase with Store {
  TradesStoreBase({required this.appStore}) : trades = <TradeListItem>[] {
    // Keep an older read from restoring deleted swaps in the list
    Trade.onChanged.stream.startWith(null).asyncMap((_) => updateTradeList()).listen(null);
  }

  AppStore appStore;

  @observable
  List<TradeListItem> trades;

  @action
  Future<void> updateTradeList() async {
    try {
      final allTrades = await Trade.getAll();
      var index = 0;
      runInAction(() {
        trades = allTrades
            .map((trade) => TradeListItem(
                  trade: trade,
                  appStore: appStore,
                  key: ValueKey('trade_list_item_${index++}_key'),
                ))
            .toList();
      });
    } catch (_) {}
  }
}
