import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/currency_provider.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_row.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_sheet.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/multi_network_currency_picker.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/pill_grid.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/single_network_currency_picker.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/stablecoins_page.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  final wbtcOnArbitrum = Erc20Token(
    name: "Wrapped BTC",
    symbol: "WBTC",
    contractAddress: "0x2f2a2543b76a4166549f7aab2e75bef0aefc5b0f",
    decimal: 8,
    tag: "ARB",
  );
  late List<CryptoCurrency> walletPicks;
  late List<CryptoCurrency> otherPicks;
  late CryptoCurrency selectedOtherAsset;
  late bool sheetClosed;

  setUp(() {
    walletPicks = [];
    otherPicks = [];
    selectedOtherAsset = CryptoCurrency.baseEth;
    sheetClosed = false;
  });

  CurrencyPickerArgs pickerArgs() => CurrencyPickerArgs(
        items: const [CryptoCurrency.xmr],
        selected: CryptoCurrency.xmr,
        filterByNetwork: WalletType.monero,
        useSingleNetworkLayout: true,
        walletName: "Main",
        onSelected: walletPicks.add,
        symbolResolver: (currency) => currency.title,
        otherAssets: CurrencyPickerArgs(
          assetGroup: SwapCurrencyStore.assetGroup,
          items: [
            CryptoCurrency.ltc,
            CryptoCurrency.btc,
            CryptoCurrency.btcln,
            ...CryptoCurrency.all.where((c) => c.title == "ETH"),
            CryptoCurrency.wbtc,
            wbtcOnArbitrum,
            CryptoCurrency.usdterc20,
            CryptoCurrency.usdttrc20,
            CryptoCurrency.usdtTon,
            CryptoCurrency.usdc,
            Erc20Token(
              name: "Other coin",
              symbol: "USDC",
              contractAddress: "0xdead",
              decimal: 6,
              tag: "BASE",
            ),
            CryptoCurrency.dai,
            CryptoCurrency.deuro,
            CryptoCurrency.pyusdEth,
          ],
          currentNetwork: WalletType.arbitrum,
          selected: selectedOtherAsset,
          onSelected: otherPicks.add,
          symbolResolver: (currency) => currency.title,
        ),
      );

  Future<void> openPicker(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await CurrencyPickerSheet.show(context: context, args: pickerArgs());
                sheetClosed = true;
              },
              child: const Text("open"),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();
    expect(find.byType(SingleNetworkCurrencyPicker), findsOneWidget);
  }

  Future<void> openOtherAssets(WidgetTester tester) async {
    await tester.tap(find.text(S.current.send_another_asset));
    await tester.pumpAndSettle();
    expect(find.byType(MultiNetworkCurrencyPicker), findsOneWidget);
  }

  Future<void> searchOtherAssets(WidgetTester tester, String query) async {
    await openPicker(tester);
    await openOtherAssets(tester);
    await tester.enterText(find.byType(TextFormField), query);
    await tester.pumpAndSettle();
  }

  Finder rowFor(CryptoCurrency currency) => find
      .byWidgetPredicate((widget) => widget is CurrencyPickerRow && widget.currency == currency)
      .first;

  testWidgets("picking from the wallet list closes the sheet", (tester) async {
    await openPicker(tester);

    await tester.tap(rowFor(CryptoCurrency.xmr));
    await tester.pumpAndSettle();

    expect(walletPicks, [CryptoCurrency.xmr]);
    expect(otherPicks, isEmpty);
    expect(find.byType(CurrencyPickerSheet), findsNothing);
    expect(sheetClosed, isTrue);
  });

  testWidgets("picking another asset closes the whole sheet", (tester) async {
    await openPicker(tester);
    await openOtherAssets(tester);

    await tester.ensureVisible(rowFor(CryptoCurrency.ltc));
    await tester.pumpAndSettle();
    await tester.tap(rowFor(CryptoCurrency.ltc));
    await tester.pumpAndSettle();

    expect(otherPicks, [CryptoCurrency.ltc]);
    expect(walletPicks, isEmpty);
    expect(find.byType(CurrencyPickerSheet), findsNothing);
    expect(sheetClosed, isTrue);
  });

  testWidgets("All Assets opens the ETH networks with the current network first", (tester) async {
    await openPicker(tester);
    await openOtherAssets(tester);

    final eth = find.byWidgetPredicate((w) => w is CurrencyPickerRow && w.currency.title == "ETH");
    expect(eth, findsNWidgets(2)); // Cryptocurrencies and All Assets
    expect(tester.widget<CurrencyPickerRow>(eth.first).isSelected, isTrue);
    await tester.ensureVisible(eth.last);
    await tester.pumpAndSettle();
    await tester.tap(eth.last);
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text("Arbitrum")).dy,
      lessThan(tester.getTopLeft(find.text("Ethereum (Native)")).dy),
    );
    expect(find.text(S.current.picker_more_networks), findsOneWidget);
    await tester.tap(find.text("Arbitrum"));
    await tester.pumpAndSettle();
    expect(otherPicks, [CryptoCurrency.arbEth]);
  });

  testWidgets("search shows one USDT row and selects the chosen network", (tester) async {
    await searchOtherAssets(tester, "usdt");

    expect(find.byType(CurrencyPickerRow), findsOneWidget);
    expect(find.text("3 Networks"), findsOneWidget);
    await tester.tap(find.byType(CurrencyPickerRow));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Tron"));
    await tester.pumpAndSettle();
    expect(otherPicks, [CryptoCurrency.usdttrc20]);
  });

  testWidgets("a search for Lightning picks BTC on Lightning directly", (tester) async {
    await searchOtherAssets(tester, "lightning");

    await tester.tap(rowFor(CryptoCurrency.btcln));
    await tester.pumpAndSettle();
    expect(otherPicks, [CryptoCurrency.btcln]);
  });

  testWidgets("searching for Wrapped Bitcoin also finds Wrapped BTC on Arbitrum", (tester) async {
    await searchOtherAssets(tester, "Wrapped Bitcoin");
    expect(find.text("2 Networks"), findsOneWidget);

    await tester.tap(find.text("Arbitrum"));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CurrencyPickerRow));
    await tester.pumpAndSettle();
    expect(otherPicks, [wbtcOnArbitrum]);
  });

  testWidgets("a user token sharing a listed symbol stays separate", (tester) async {
    await searchOtherAssets(tester, "USDC");

    expect(find.byType(CurrencyPickerRow), findsNWidgets(2));
    await tester.tap(rowFor(CryptoCurrency.usdc));
    await tester.pumpAndSettle();
    expect(otherPicks, [CryptoCurrency.usdc]);
  });

  testWidgets("searching by catalog symbol keeps a renamed token's group selected", (tester) async {
    selectedOtherAsset = Erc20Token(
      name: wbtcOnArbitrum.name,
      symbol: "BTC",
      contractAddress: wbtcOnArbitrum.contractAddress,
      decimal: wbtcOnArbitrum.decimal,
      tag: wbtcOnArbitrum.tag,
    );

    await searchOtherAssets(tester, "WBTC");
    expect(tester.widget<CurrencyPickerRow>(rowFor(CryptoCurrency.wbtc)).isSelected, isTrue);
  });

  testWidgets("picking a stablecoin network closes the whole sheet", (tester) async {
    await openPicker(tester);
    await openOtherAssets(tester);

    await tester.tap(find.descendant(of: find.byType(PillGrid), matching: find.text("USDT")));
    await tester.pumpAndSettle();
    await tester.tap(find.text(walletTypeToString(WalletType.tron)));
    await tester.pumpAndSettle();

    expect(otherPicks, [CryptoCurrency.usdttrc20]);
    expect(find.byType(CurrencyPickerSheet), findsNothing);
    expect(sheetClosed, isTrue);
  });

  testWidgets("picking a More Networks chain from See All closes the whole sheet", (tester) async {
    await openPicker(tester);
    await openOtherAssets(tester);

    await tester.tap(
      find.descendant(of: find.byType(PillGrid), matching: find.text(S.current.picker_see_all)),
    );
    await tester.pumpAndSettle();
    await tester
        .tap(find.descendant(of: find.byType(StablecoinsPage), matching: find.text("USDT")));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.picker_more_networks));
    await tester.pumpAndSettle();
    await tester.tap(find.text("TON"));
    await tester.pumpAndSettle();

    expect(otherPicks, [CryptoCurrency.usdtTon]);
    expect(find.byType(CurrencyPickerSheet), findsNothing);
    expect(sheetClosed, isTrue);
  });

  testWidgets("going back from other assets keeps the wallet list open", (tester) async {
    await openPicker(tester);
    await openOtherAssets(tester);

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();

    expect(find.byType(SingleNetworkCurrencyPicker), findsOneWidget);
    expect(find.byType(MultiNetworkCurrencyPicker), findsNothing);
    expect(otherPicks, isEmpty);
    expect(sheetClosed, isFalse);
  });
}
