import "package:cake_wallet/order/order.dart";
import 'package:cake_wallet/order/order_provider_description.dart';
import 'package:cake_wallet/order/order_source_description.dart';
import 'package:cake_wallet/view_model/dashboard/order_list_item.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:mobx/mobx.dart';

part 'order_filter_store.g.dart';

class OrderFilterStore = OrderFilterStoreBase with _$OrderFilterStore;

abstract class OrderFilterStoreBase with Store {
  OrderFilterStoreBase() : displayCakePay = true;

  @observable
  bool displayCakePay;

  @computed
  bool get displayAllOrders => displayCakePay;

  @action
  void toggleDisplayOrder(OrderProviderDescription provider) {
    switch (provider) {
      case OrderProviderDescription.cakePay:
        displayCakePay = !displayCakePay;
        break;
    }
  }

  List<OrderListItem> filtered({
    required List<OrderListItem> orders,
    required WalletBase wallet,
  }) {
    if (!displayCakePay) return <OrderListItem>[];

    return orders.where((item) {
      final order = item.order;
      return order.walletId == wallet.id &&
          order.source == OrderSourceDescription.order &&
          order.orderProvider == OrderProviderDescription.cakePay &&
          _isOrderInAccount(order, wallet);
    }).toList();
  }

  bool _isOrderInAccount(Order order, WalletBase wallet) =>
      order.accountIndex == -1 ||
          switch (wallet.type) {
                .monero || .bitcoin => order.accountIndex == wallet.currentAccountIndex,
            _ => true,
          };
}
