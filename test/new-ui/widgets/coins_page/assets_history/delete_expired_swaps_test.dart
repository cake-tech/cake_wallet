import "package:cake_wallet/di.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/delete_expired_swaps.dart";
import "package:cake_wallet/src/screens/trade_details/trade_details_page.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/theme_classes/light_theme.dart";
import "package:cake_wallet/view_model/trade_details_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:intl/date_symbol_data_local.dart";
import "package:mocktail/mocktail.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

class _AppStore extends Mock implements AppStore {}

class _SettingsStore extends Mock implements SettingsStore {}

class _Wallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

void main() {
  late _AppStore app;
  late _Wallet wallet;
  late Future<bool> result;

  setUp(() async {
    app = _AppStore();
    wallet = _Wallet();
    when(() => app.wallet).thenReturn(wallet);
    when(() => wallet.id).thenReturn("one");
    when(() => wallet.name).thenReturn("Sample wallet");

    sqfliteFfiInit();
    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await createTradeTable(db!);
    for (final id in ["a", "b"]) {
      await db!.insert(Trade.tableName, {
        Trade.selfIdColumn: id,
        "walletId": "one",
        "state": TradeState.expired.raw,
      });
    }
  });

  tearDown(() async {
    await db?.close();
    db = null;
  });

  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale("en"),
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              result = confirmDeleteExpiredSwaps(
                context,
                appStore: app,
                tradeIds: {"a", "b"},
                title: S.of(context).clear_expired_swaps,
              );
            },
            child: const Text("Open"),
          ),
        ),
      ),
    );
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(find.text("Clear all expired swaps (2)"), findsOneWidget);
    expect(find.textContaining("Sample wallet"), findsOneWidget);
  }

  testWidgets("details offer deletion only for an expired swap in this wallet", (tester) async {
    final settings = _SettingsStore();
    when(() => settings.languageCode).thenReturn("en");
    getIt.registerSingleton<SettingsStore>(settings);
    addTearDown(() => getIt.unregister<SettingsStore>());
    await initializeDateFormatting("en");
    await S.delegate.load(const Locale("en"));

    final trade = Trade(
      id: "a",
      walletId: "one",
      provider: ExchangeProviderDescription.sideShift,
      state: TradeState.expired,
      depositAmount: Money.parse("1", CryptoCurrency.btc),
      payoutAmount: Money.parse("1", CryptoCurrency.xmr),
      fundingAddress: "funding",
      payoutAddress: "payout",
      refundAddress: "refund",
    );
    final details = TradeDetailsViewModel(tradeForDetails: trade, appStore: app);
    final delete = find.text("Delete expired swap", skipOffstage: false);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale("en"),
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(body: TradeDetailsPageBody(details, LightTheme())),
      ),
    );
    await tester.pumpAndSettle();
    expect(delete, findsOneWidget);
    details.trade = trade.copyWith(state: TradeState.completed);
    await tester.pumpAndSettle();
    expect(delete, findsNothing);
    details.trade = trade.copyWith(walletId: "two");
    await tester.pumpAndSettle();
    expect(delete, findsNothing);
  });

  testWidgets("cancelling leaves both records intact", (tester) async {
    await openDialog(tester);
    await tester.tap(find.text("Cancel"));
    await tester.pumpAndSettle();

    expect(await result, isFalse);
    expect(await db!.query(Trade.tableName), hasLength(2));
  });

  testWidgets("switching wallets while confirming aborts deletion", (tester) async {
    await openDialog(tester);
    when(() => wallet.id).thenReturn("two");
    await tester.tap(find.text("Delete"));
    await tester.pumpAndSettle();

    expect(await result, isFalse);
    expect(await db!.query(Trade.tableName), hasLength(2));
  });

  testWidgets("only explicit confirmation removes records", (tester) async {
    await openDialog(tester);
    expect(await db!.query(Trade.tableName), hasLength(2));
    await tester.tap(find.text("Delete"));
    await tester.pumpAndSettle();

    expect(await result, isTrue);
    expect(await db!.query(Trade.tableName), isEmpty);
  });
}
