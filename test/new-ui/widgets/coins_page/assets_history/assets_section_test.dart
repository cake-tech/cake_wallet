import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/asset_tile.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/assets_section.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_provider.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" show Observable, runInAction;
import "package:mocktail/mocktail.dart";

String ltr(String amount) => "\u2066$amount\u2069";

class _MockDashboardViewModel extends Mock implements DashboardViewModel {}

class _MockBalanceViewModel extends Mock implements BalanceViewModel {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _FakeSettingsStore extends Fake implements SettingsStore {
  _FakeSettingsStore({bool showFiatIsoCode = false}) : isoCode = Observable(showFiatIsoCode);

  final Observable<bool> isoCode;

  @override
  BitcoinAmountDisplayMode get displayAmountsInSatoshi => BitcoinAmountDisplayMode.bitcoin;

  @override
  BalanceDisplayMode get balanceDisplayMode => BalanceDisplayMode.fullBalance;

  @override
  bool get showFiatIsoCode => isoCode.value;
}

Widget _wrapWithMoneySettings(SettingsStore settingsStore, Widget child) => MaterialApp(
      home: MoneySettingsProvider(
        settingsStore: settingsStore,
        child: Scaffold(body: child),
      ),
    );

class _TestBalance extends Balance {
  _TestBalance(CryptoCurrency currency, String available, {String? secondAvailable})
      : super(
          Money.parse(available, currency),
          Money.zero(currency),
          secondAvailable: secondAvailable == null ? null : Money.parse(secondAvailable, currency),
        );
}

/// One unit of [currency] is worth 100 USD.
ExchangeRate _usdRate(Currency currency) =>
    ExchangeRate.fromAmounts(Money.parse("1", currency), Money.parse("100", FiatCurrency.usd));

void main() {
  testWidgets("redraws the fiat value when the currency format changes", (tester) async {
    final settingsStore = _FakeSettingsStore();
    const asset = CryptoCurrency(title: "TST", name: "tst", decimals: 8);
    final wallet = _MockWallet();
    when(() => wallet.currency).thenReturn(CryptoCurrency.btc);
    final balances = _MockBalanceViewModel();
    when(() => balances.formattedBalances).thenAnswer(
      (_) => [
        BalanceRecord(
          raw: _TestBalance(asset, "0.1234"),
          exchangeRate: _usdRate(asset),
          asset: asset,
          secondAsset: asset,
          fiatCurrency: FiatCurrency.usd,
        ),
      ],
    );
    final dashboard = _MockDashboardViewModel();
    when(() => dashboard.hasMweb).thenReturn(false);
    when(() => dashboard.mwebEnabled).thenReturn(false);
    when(() => dashboard.balanceViewModel).thenReturn(balances);
    when(() => dashboard.isEnabledSwapAction).thenReturn(false);
    when(() => dashboard.showBridge(asset)).thenReturn(false);
    when(() => dashboard.wallet).thenReturn(wallet);

    await tester.pumpWidget(
      _wrapWithMoneySettings(
        settingsStore,
        CustomScrollView(slivers: [AssetsSection(dashboardViewModel: dashboard)]),
      ),
    );

    expect(find.text(ltr(r"$12.34")), findsOneWidget);

    runInAction(() => settingsStore.isoCode.value = true);
    await tester.pump();

    expect(find.text(ltr("USD 12.34")), findsOneWidget);
  });

  testWidgets("shows each Litecoin tile's own fiat value when MWEB is on", (tester) async {
    final settingsStore = _FakeSettingsStore();
    final wallet = _MockWallet();
    when(() => wallet.currency).thenReturn(CryptoCurrency.ltc);
    final balances = _MockBalanceViewModel();
    when(() => balances.formattedBalances).thenReturn([
      BalanceRecord(
        raw: _TestBalance(CryptoCurrency.ltc, "0.1234", secondAvailable: "0.5678"),
        exchangeRate: _usdRate(CryptoCurrency.ltc),
        asset: CryptoCurrency.ltc,
        secondAsset: CryptoCurrency.ltc,
        fiatCurrency: FiatCurrency.usd,
      ),
    ]);
    final dashboard = _MockDashboardViewModel();
    when(() => dashboard.hasMweb).thenReturn(true);
    when(() => dashboard.mwebEnabled).thenReturn(true);
    when(() => dashboard.balanceViewModel).thenReturn(balances);
    when(() => dashboard.isEnabledSwapAction).thenReturn(false);
    when(() => dashboard.wallet).thenReturn(wallet);

    await tester.pumpWidget(
      _wrapWithMoneySettings(
        settingsStore,
        CustomScrollView(slivers: [AssetsSection(dashboardViewModel: dashboard)]),
      ),
    );

    final tiles = find.byType(AssetTile);
    expect(tiles, findsNWidgets(2));
    expect(find.descendant(of: tiles.at(0), matching: find.text(ltr(r"$12.34"))), findsOneWidget);
    expect(find.descendant(of: tiles.at(1), matching: find.text(ltr(r"$56.78"))), findsOneWidget);
  });
}
