import "package:cake_wallet/core/key_service.dart";
import "package:cake_wallet/core/trade_monitor.dart";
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
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" show ObservableMap;
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockBalanceViewModel extends Mock implements BalanceViewModel {}

class _MockTradeMonitor extends Mock implements TradeMonitor {}

class _MockAppStore extends Mock implements AppStore {}

class _MockTradesStore extends Mock implements TradesStore {}

class _MockTradeFilterStore extends Mock implements TradeFilterStore {}

class _MockOrderFilterStore extends Mock implements OrderFilterStore {}

class _MockTransactionFilterStore extends Mock implements TransactionFilterStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockOrdersStore extends Mock implements OrdersStore {}

class _MockAnonpayTransactionsStore extends Mock implements AnonpayTransactionsStore {}

class _MockPayjoinTransactionsStore extends Mock implements PayjoinTransactionsStore {}

class _MockKeyService extends Mock implements KeyService {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _MockWalletInfo extends Mock implements WalletInfo {}

class _MockTransactionHistory extends Mock implements TransactionHistoryBase<TransactionInfo> {}

class _MockTransactionNotesStore extends Mock implements TransactionNotesStore {}

class _FakeTransactionInfo extends TransactionInfo {
  _FakeTransactionInfo(String hash, Money amount) {
    id = hash;
    txHash = hash;
    this.amount = amount;
    direction = TransactionDirection.incoming;
    isPending = false;
    confirmations = 1;
    date = DateTime.utc(2026, 12, 31);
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
  late ObservableMap<String, TransactionInfo> history;
  late _DashboardViewModelProbe viewModel;

  BitcoinCashToken token({String name = "Moria USD", String symbol = "MUSD", int decimals = 6}) =>
      BitcoinCashToken(
        name: name,
        symbol: symbol,
        category: "905c7a59452f4d2bad9a5d4938dd1c3e08aa77148b34d42ec5d5b7e419216e70",
        decimal: decimals,
      );

  List<String> shown() => [
    for (final item in viewModel.transactions)
      "${item.transaction.id} ${item.transaction.amount.currency.symbol}",
  ];

  Future<void> historyIsShown() => Future<void>.delayed(const Duration(milliseconds: 400));

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final wallet = _MockWallet();
    final settingsStore = _MockSettingsStore();
    final walletInfo = _MockWalletInfo();
    final transactionHistory = _MockTransactionHistory();
    final appStore = _MockAppStore();
    final tradesStore = _MockTradesStore();
    final tradeMonitor = _MockTradeMonitor();
    history = ObservableMap.of({
      "payment in BCH": _FakeTransactionInfo(
        "payment in BCH",
        Money.fromInt(5000, CryptoCurrency.bch),
      ),
      "payment in MUSD": _FakeTransactionInfo(
        "payment in MUSD",
        Money.fromInt(1000, CryptoCurrency.bch),
      ),
    });

    when(() => appStore.wallet).thenReturn(wallet);
    when(() => wallet.name).thenReturn("BCH Wallet");
    when(() => wallet.id).thenReturn("bch-wallet");
    when(() => wallet.type).thenReturn(WalletType.bitcoinCash);
    when(() => wallet.currency).thenReturn(CryptoCurrency.bch);
    when(() => wallet.hasNativeAccounts).thenReturn(false);
    when(() => wallet.walletInfo).thenReturn(walletInfo);
    when(() => walletInfo.showSeedBackupReminder).thenReturn(false);
    when(() => walletInfo.isMultiAccountsEnabled).thenReturn(false);
    when(() => wallet.transactionHistory).thenReturn(transactionHistory);
    when(() => transactionHistory.transactions).thenReturn(history);
    when(() => settingsStore.mwebAlwaysScan).thenReturn(false);
    when(() => tradesStore.trades).thenReturn(const []);
    when(() => tradeMonitor.monitorActiveTrades(any())).thenReturn(null);

    viewModel = _DashboardViewModelProbe(
      balanceViewModel: _MockBalanceViewModel(),
      accountListViewModelFactory: () => null,
      tradeMonitor: tradeMonitor,
      appStore: appStore,
      tradesStore: tradesStore,
      tradeFilterStore: _MockTradeFilterStore(),
      orderFilterStore: _MockOrderFilterStore(),
      transactionFilterStore: _MockTransactionFilterStore(),
      settingsStore: settingsStore,
      ordersStore: _MockOrdersStore(),
      anonpayTransactionsStore: _MockAnonpayTransactionsStore(),
      payjoinTransactionsStore: _MockPayjoinTransactionsStore(),
      transactionNotesStore: _MockTransactionNotesStore(),
      sharedPreferences: await SharedPreferences.getInstance(),
      keyService: _MockKeyService(),
    );
  });

  test("a payment shows its token as soon as the wallet knows the token", () async {
    expect(shown(), ["payment in BCH BCH", "payment in MUSD BCH"]);

    history["payment in MUSD"] = _FakeTransactionInfo(
      "payment in MUSD",
      Money.fromInt(12340000, token()),
    );
    await historyIsShown();

    expect(shown(), ["payment in BCH BCH", "payment in MUSD MUSD"]);
  });

  test("a payment follows a corrected name, symbol or number of decimals", () async {
    for (final corrected in [
      token(symbol: "MSUD"),
      token(),
      token(decimals: 2),
      token(name: "Moria", decimals: 2),
    ]) {
      history["payment in MUSD"] = _FakeTransactionInfo(
        "payment in MUSD",
        Money.fromInt(12340000, corrected),
      );
      await historyIsShown();

      final currency = viewModel.transactions.last.transaction.amount.currency;
      expect(currency, isA<BitcoinCashToken>());
      expect((currency as BitcoinCashToken).toMap(), corrected.toMap());
    }
  });
}
