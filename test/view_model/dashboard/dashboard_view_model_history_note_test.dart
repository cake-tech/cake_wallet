import "dart:async";

import "package:cake_wallet/core/csv_export_service.dart";
import "package:cake_wallet/core/key_service.dart";
import "package:cake_wallet/core/trade_monitor.dart";
import "package:cake_wallet/entities/transaction_description.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/store/anonpay/anonpay_transactions_store.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/order_filter_store.dart";
import "package:cake_wallet/store/dashboard/orders_store.dart";
import "package:cake_wallet/store/dashboard/payjoin_transactions_store.dart";
import "package:cake_wallet/store/dashboard/trade_filter_store.dart";
import "package:cake_wallet/store/dashboard/trades_store.dart";
import "package:cake_wallet/store/dashboard/transaction_filter_store.dart";
import "package:cake_wallet/store/dashboard/transaction_notes_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cake_wallet/view_model/dashboard/trade_list_item.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/foundation.dart";
import "package:flutter_test/flutter_test.dart";
import "package:hive/hive.dart";
import "package:mobx/mobx.dart" show ObservableMap;
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockBalanceViewModel extends Mock implements BalanceViewModel {}

class _MockTradeMonitor extends Mock implements TradeMonitor {}

class _MockAppStore extends Mock implements AppStore {}

class _MockTradesStore extends Mock implements TradesStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockOrdersStore extends Mock implements OrdersStore {}

class _MockAnonpayTransactionsStore extends Mock implements AnonpayTransactionsStore {}

class _MockPayjoinTransactionsStore extends Mock implements PayjoinTransactionsStore {}

class _MockKeyService extends Mock implements KeyService {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _MockWalletInfo extends Mock implements WalletInfo {}

class _MockWalletAddresses extends Mock implements WalletAddresses {}

class _MockTransactionHistory extends Mock implements TransactionHistoryBase<TransactionInfo> {}

class _FakeDescriptionBox implements Box<TransactionDescription> {
  _FakeDescriptionBox(this.descriptions);

  final List<TransactionDescription> descriptions;

  @override
  Iterable<TransactionDescription> get values => descriptions;

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not faked");
}

class _FakeTransactionInfo extends TransactionInfo {
  _FakeTransactionInfo(String hash, {bool isReplaced = false, String? evmSignatureName}) {
    id = hash;
    txHash = hash;
    amount = Money.fromInt(1, CryptoCurrency.nano);
    direction = TransactionDirection.outgoing;
    isPending = false;
    date = DateTime.utc(2026, 11, 19);
    this.isReplaced = isReplaced;
    this.evmSignatureName = evmSignatureName;
  }
}

class _DashboardViewModelProbe extends DashboardViewModelBase {
  _DashboardViewModelProbe({
    required super.balanceViewModel,
    required super.accountListViewModelFactory,
    required super.tradeMonitor,
    required super.appStore,
    required super.tradesStore,
    required super.tradeFilterStore,
    required super.orderFilterStore,
    required super.transactionFilterStore,
    required super.settingsStore,
    required super.ordersStore,
    required super.anonpayTransactionsStore,
    required super.payjoinTransactionsStore,
    required super.transactionNotesStore,
    required super.sharedPreferences,
    required super.keyService,
  });

  @override
  void loadFilterItems() {}

  @override
  Future<void> loadCardDesigns() => Future<void>.value();

  @override
  Future<bool> isBackgroundSyncEnabled() async => false;

  @override
  Future<bool> isBatteryOptimizationEnabled() async => false;
}

void main() {
  late _MockWallet wallet;
  late _MockSettingsStore settingsStore;
  late _DashboardViewModelProbe viewModel;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    wallet = _MockWallet();
    settingsStore = _MockSettingsStore();
    final walletInfo = _MockWalletInfo();
    final walletAddresses = _MockWalletAddresses();
    final transactionHistory = _MockTransactionHistory();
    final appStore = _MockAppStore();
    final tradesStore = _MockTradesStore();
    final tradeMonitor = _MockTradeMonitor();

    when(() => appStore.wallet).thenReturn(wallet);
    when(() => wallet.name).thenReturn("Nano Wallet");
    when(() => wallet.id).thenReturn("nano-wallet");
    when(() => wallet.type).thenReturn(WalletType.nano);
    when(() => wallet.hasNativeAccounts).thenReturn(false);
    when(() => wallet.walletInfo).thenReturn(walletInfo);
    when(() => walletInfo.showSeedBackupReminder).thenReturn(false);
    when(() => walletInfo.isMultiAccountsEnabled).thenReturn(false);
    when(() => wallet.walletAddresses).thenReturn(walletAddresses);
    when(() => walletAddresses.primaryAddress).thenReturn("nano_primary");
    when(() => wallet.transactionHistory).thenReturn(transactionHistory);
    when(() => transactionHistory.transactions)
        .thenReturn(ObservableMap<String, TransactionInfo>());
    when(() => settingsStore.mwebAlwaysScan).thenReturn(false);
    when(() => settingsStore.showTransactionNotesInHistory).thenReturn(true);
    when(() => tradesStore.trades).thenReturn(const []);
    when(() => tradeMonitor.monitorActiveTrades(any())).thenReturn(null);

    viewModel = _DashboardViewModelProbe(
      balanceViewModel: _MockBalanceViewModel(),
      accountListViewModelFactory: () => null,
      tradeMonitor: tradeMonitor,
      appStore: appStore,
      tradesStore: tradesStore,
      tradeFilterStore: TradeFilterStore(await SharedPreferences.getInstance()),
      orderFilterStore: OrderFilterStore(),
      transactionFilterStore: TransactionFilterStore(appStore),
      settingsStore: settingsStore,
      ordersStore: _MockOrdersStore(),
      anonpayTransactionsStore: _MockAnonpayTransactionsStore(),
      payjoinTransactionsStore: _MockPayjoinTransactionsStore(),
      transactionNotesStore: TransactionNotesStore(
        transactionDescriptionSource: _FakeDescriptionBox([
          TransactionDescription(id: "tx1_nano_primary", transactionNote: "Rent"),
          TransactionDescription(id: "tx2_nano_other", transactionNote: "Other wallet"),
        ]),
      ),
      sharedPreferences: await SharedPreferences.getInstance(),
      keyService: _MockKeyService(),
    );
  });

  test("historyNote returns the wallet's note only while Show Notes on History is on", () {
    expect(viewModel.historyNote(_FakeTransactionInfo("tx1")), "Rent");
    expect(viewModel.historyNote(_FakeTransactionInfo("tx2")), "");

    when(() => settingsStore.showTransactionNotesInHistory).thenReturn(false);
    expect(viewModel.historyNote(_FakeTransactionInfo("tx1")), "");
  });

  test("hide expired applies before date headings and the home limit, but not to CSV", () async {
    TradeListItem swap(String id, TradeState state, int days, {String walletId = "nano-wallet"}) =>
        TradeListItem(
          key: ValueKey(id),
          appStore: viewModel.appStore,
          trade: Trade(
            id: id,
            provider: ExchangeProviderDescription.sideShift,
            state: state,
            walletId: walletId,
            createdAt: DateTime.utc(2025, 1, days),
            depositAmount: Money.parse("1", CryptoCurrency.nano),
            payoutAmount: Money.parse("0.1", CryptoCurrency.btc),
            fundingAddress: "funding",
            payoutAddress: "payout",
            refundAddress: "refund",
          ),
        );

    final expired = swap("expired-id", TradeState.expired, 32);
    final visible = [
      swap("completed", TradeState.completed, 20),
      swap("failed", TradeState.failed, 10),
      swap("pending", TradeState.pending, 1),
    ];
    when(() => viewModel.tradesStore.trades).thenReturn([
      expired,
      ...visible,
      swap("other-wallet", TradeState.expired, 40, walletId: "other"),
    ]);
    when(() => viewModel.ordersStore.orders).thenReturn([]);
    when(() => viewModel.anonpayTransactionsStore.transactions).thenReturn([]);
    when(() => viewModel.payjoinTransactionsStore.transactions).thenReturn([]);
    await viewModel.tradeFilterStore.setHideExpiredSwaps(value: true);

    expect(viewModel.items, [anything, ...visible]);
    expect(viewModel.itemsShort, visible);
    expect(viewModel.expiredSwapIds, {"expired-id"});
    final csv = CsvExportService(transactionDescriptionBox: _FakeDescriptionBox([]))
        .buildCsvContent(viewModel.itemsForExport);
    expect(csv, contains("expired-id"));
    expect(csv, isNot(contains("other-wallet")));

    await viewModel.tradeFilterStore.setHideExpiredSwaps(value: false);
    expect(viewModel.itemsShort.first, expired);
    viewModel.tradeFilterStore.toggleDisplayExchange(ExchangeProviderDescription.sideShift);
    expect(viewModel.items, isEmpty);
    expect(viewModel.itemsForExport, isEmpty);
    expect(viewModel.expiredSwapIds, {"expired-id"});
  });

  test("historyNote leaves a fee-bumped Bitcoin transaction marked (replaced)", () {
    when(() => wallet.type).thenReturn(WalletType.bitcoin);

    expect(viewModel.historyNote(_FakeTransactionInfo("tx1", isReplaced: true)), "");
    expect(viewModel.historyNote(_FakeTransactionInfo("tx1")), "Rent");
  });

  test("historyNote leaves an Ethereum approval marked (approval)", () {
    when(() => wallet.chainId).thenReturn(1);

    expect(viewModel.historyNote(_FakeTransactionInfo("tx1", evmSignatureName: "approval")), "");
  });
}
