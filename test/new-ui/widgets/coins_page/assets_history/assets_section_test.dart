import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/asset_tile.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/assets_section.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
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

class _MockBalance extends Mock implements Balance {}

void main() {
  Future<void> pumpSingleAsset(
    WidgetTester tester, {
    required CryptoCurrency walletCurrency,
    required bool hasManageAssets,
    Observable<bool>? showFiatIsoCode,
  }) async {
    const asset = CryptoCurrency(title: "TST", name: "tst", decimals: 8);
    final wallet = _MockWallet();
    when(() => wallet.currency).thenReturn(walletCurrency);
    final balances = _MockBalanceViewModel();
    when(() => balances.isHomeScreenSettingsEnabled).thenReturn(hasManageAssets);
    when(() => balances.formattedBalances).thenAnswer(
      (_) => [
        BalanceRecord(
          raw: _MockBalance(),
          availableBalance: "1",
          additionalBalance: "0",
          secondAvailableBalance: "0",
          secondAdditionalBalance: "0",
          frozenBalance: "0",
          fiatAvailableBalanceRaw: "12.34",
          fiatAdditionalBalanceRaw: "0",
          fiatFrozenBalanceRaw: "0",
          fiatSecondAvailableBalanceRaw: "0",
          fiatSecondAdditionalBalanceRaw: "0",
          asset: asset,
          secondAsset: asset,
          fiatCurrency: FiatCurrency.usd,
          showFiatIsoCode: showFiatIsoCode?.value ?? false,
          formattedAssetTitle: "TST",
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
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(slivers: [AssetsSection(dashboardViewModel: dashboard)]),
        ),
      ),
    );
  }

  testWidgets("redraws the fiat value when the currency format changes", (tester) async {
    final showFiatIsoCode = Observable(false);
    await pumpSingleAsset(
      tester,
      walletCurrency: CryptoCurrency.btc,
      hasManageAssets: false,
      showFiatIsoCode: showFiatIsoCode,
    );
    expect(find.text(ltr(r"$12.34")), findsOneWidget);

    runInAction(() => showFiatIsoCode.value = true);
    await tester.pump();

    expect(find.text(ltr("USD 12.34")), findsOneWidget);
  });

  testWidgets("shows Manage Assets below the last asset when enabled", (tester) async {
    await pumpSingleAsset(tester, walletCurrency: CryptoCurrency.eth, hasManageAssets: true);

    final asset = find.byType(AssetTile);
    final manageAssets = find.text(S.current.manage_assets);
    expect(tester.widget<AssetTile>(asset).isLast, isFalse);
    expect(tester.getTopLeft(manageAssets).dy, greaterThan(tester.getBottomLeft(asset).dy));
  });

  testWidgets("shows each Litecoin tile's own fiat value when MWEB is on", (tester) async {
    final wallet = _MockWallet();
    when(() => wallet.currency).thenReturn(CryptoCurrency.ltc);
    final balances = _MockBalanceViewModel();
    when(() => balances.isHomeScreenSettingsEnabled).thenReturn(false);
    when(() => balances.formattedBalances).thenReturn([
      BalanceRecord(
        raw: _MockBalance(),
        availableBalance: "1",
        additionalBalance: "0",
        secondAvailableBalance: "2",
        secondAdditionalBalance: "0",
        frozenBalance: "0",
        fiatAvailableBalanceRaw: "12.34",
        fiatAdditionalBalanceRaw: "0",
        fiatFrozenBalanceRaw: "0",
        fiatSecondAvailableBalanceRaw: "56.78",
        fiatSecondAdditionalBalanceRaw: "0",
        asset: CryptoCurrency.ltc,
        secondAsset: CryptoCurrency.ltc,
        fiatCurrency: FiatCurrency.usd,
        showFiatIsoCode: false,
        formattedAssetTitle: "LTC",
      ),
    ]);
    final dashboard = _MockDashboardViewModel();
    when(() => dashboard.hasMweb).thenReturn(true);
    when(() => dashboard.mwebEnabled).thenReturn(true);
    when(() => dashboard.balanceViewModel).thenReturn(balances);
    when(() => dashboard.isEnabledSwapAction).thenReturn(false);
    when(() => dashboard.wallet).thenReturn(wallet);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(slivers: [AssetsSection(dashboardViewModel: dashboard)]),
        ),
      ),
    );

    final tiles = find.byType(AssetTile);
    expect(tiles, findsNWidgets(2));
    expect(find.descendant(of: tiles.at(0), matching: find.text(ltr(r"$12.34"))), findsOneWidget);
    expect(find.descendant(of: tiles.at(1), matching: find.text(ltr(r"$56.78"))), findsOneWidget);
  });
}
