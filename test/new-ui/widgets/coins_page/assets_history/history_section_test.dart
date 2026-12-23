import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/history_section.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cake_wallet/view_model/dashboard/transaction_list_item.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockDashboardViewModel extends Mock implements DashboardViewModel {}

class _MockBalanceViewModel extends Mock implements BalanceViewModel {}

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _FakeTransactionInfo extends TransactionInfo {
  _FakeTransactionInfo(
    String txId,
    TransactionDirection direction,
    String amount, {
    bool isReplaced = false,
    bool isPending = false,
  }) {
    id = txId;
    txHash = txId;
    this.amount = Money.parse(amount, CryptoCurrency.xmr);
    this.direction = direction;
    this.isReplaced = isReplaced;
    this.isPending = isPending;
    date = DateTime.now();
    confirmations = isPending ? 0 : 10;
  }
}

void main() {
  late ThemeStore themeStore;
  late _MockDashboardViewModel dashboardViewModel;
  late _MockBalanceViewModel balanceViewModel;
  late _MockAppStore appStore;

  setUpAll(() {
    S.current = const S();
    registerFallbackValue(_FakeTransactionInfo("fallback", TransactionDirection.incoming, "0"));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    themeStore = ThemeStore()..sharedPreferences = await SharedPreferences.getInstance();
    getIt.registerSingleton<ThemeStore>(themeStore);

    final wallet = _MockWallet();
    when(() => wallet.type).thenReturn(WalletType.monero);
    when(() => wallet.currency).thenReturn(CryptoCurrency.xmr);

    final settingsStore = _MockSettingsStore();
    when(() => settingsStore.languageCode).thenReturn("en");
    when(() => settingsStore.fiatCurrency).thenReturn(FiatCurrency.usd);
    when(() => settingsStore.showFiatIsoCode).thenReturn(false);
    appStore = _MockAppStore();
    when(() => appStore.settingsStore).thenReturn(settingsStore);

    balanceViewModel = _MockBalanceViewModel();
    when(() => balanceViewModel.wallet).thenReturn(wallet);
    when(() => balanceViewModel.price).thenReturn(400);
    when(() => balanceViewModel.displayMode).thenReturn(BalanceDisplayMode.displayableBalance);

    dashboardViewModel = _MockDashboardViewModel();
    when(() => dashboardViewModel.wallet).thenReturn(wallet);
    when(() => dashboardViewModel.getTransactionType(any())).thenReturn("");
    when(() => dashboardViewModel.historyNote(any())).thenReturn("");
  });

  tearDown(() => getIt.unregister<ThemeStore>());

  Future<void> pumpHistory(WidgetTester tester, List<TransactionInfo> transactions) async {
    when(() => dashboardViewModel.items).thenReturn([
      for (final transaction in transactions)
        TransactionListItem(
          transaction: transaction,
          balanceViewModel: balanceViewModel,
          appStore: appStore,
          key: ValueKey(transaction.id),
        ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              HistorySection(
                dashboardViewModel: dashboardViewModel,
                short: false,
                roundedTopSection: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Color? amountColor(WidgetTester tester, String amount) =>
      tester.widget<Text>(find.text(amount)).style?.color;

  testWidgets("signs confirmed and pending amounts but not zero or fee-bumped ones", (
    tester,
  ) async {
    await pumpHistory(tester, [
      _FakeTransactionInfo("received", TransactionDirection.incoming, "0.124"),
      _FakeTransactionInfo("sent", TransactionDirection.outgoing, "0.012"),
      _FakeTransactionInfo("receiving", TransactionDirection.incoming, "0.7", isPending: true),
      _FakeTransactionInfo("sending", TransactionDirection.outgoing, "0.3", isPending: true),
      _FakeTransactionInfo("zero", TransactionDirection.incoming, "0"),
      _FakeTransactionInfo("bumped", TransactionDirection.outgoing, "0.5", isReplaced: true),
    ]);

    final green = themeStore.currentTheme.customColors.receivedAmountColor;
    expect(amountColor(tester, "+0.124 XMR"), green);
    expect(amountColor(tester, "-0.012 XMR"), isNot(green));
    expect(amountColor(tester, "+0.7 XMR"), green);
    expect(amountColor(tester, "-0.3 XMR"), isNot(green));
    expect(amountColor(tester, "0 XMR"), isNot(green));
    expect(find.text("0.5 XMR"), findsOneWidget);
  });

  testWidgets("shows no direction while the amount is still loading", (tester) async {
    final loading = _FakeTransactionInfo("loading", TransactionDirection.incoming, "0.124")
      ..additionalInfo["isWalletDisplayAmountExact"] = false;
    await pumpHistory(tester, [loading]);

    expect(find.text(S.current.transaction), findsOneWidget);
    expect(find.textContaining("+"), findsNothing);
    final green = themeStore.currentTheme.customColors.receivedAmountColor;
    expect(
      tester.widgetList<Text>(find.text(S.current.loading_three_dots)).map((t) => t.style?.color),
      everyElement(isNot(green)),
    );
    expect(
      tester.widget<CakeImageWidget>(find.byType(CakeImageWidget)).imageUrl,
      "assets/new-ui/history.svg",
    );
  });

  testWidgets("leaves hidden amounts unsigned", (tester) async {
    when(() => balanceViewModel.displayMode).thenReturn(BalanceDisplayMode.hiddenBalance);
    await pumpHistory(tester, [
      _FakeTransactionInfo("received", TransactionDirection.incoming, "0.124"),
    ]);

    expect(find.text("---"), findsNWidgets(2));
    expect(find.textContaining("+"), findsNothing);
  });
}
