import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_row.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_sheet.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/multi_network_currency_picker.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/pill_grid.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/single_network_currency_picker.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/stablecoins_page.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";

class _FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  _FakeMoneySettingsCubit()
    : super(
        const MoneySettingsState(
          bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
          displayMode: BalanceDisplayMode.displayableBalance,
        ),
      );
}

void main() {
  late List<CryptoCurrency> walletPicks;
  late List<CryptoCurrency> otherPicks;
  late bool sheetClosed;

  setUp(() {
    walletPicks = [];
    otherPicks = [];
    sheetClosed = false;
  });

  CurrencyPickerArgs pickerArgs() => CurrencyPickerArgs(
    items: const [CryptoCurrency.xmr],
    selected: CryptoCurrency.xmr,
    filterByNetwork: WalletType.monero,
    useSingleNetworkLayout: true,
    walletName: "Main",
    onSelected: walletPicks.add,
    otherAssets: CurrencyPickerArgs(
      items: const [
        CryptoCurrency.btc,
        CryptoCurrency.usdterc20,
        CryptoCurrency.usdttrc20,
        CryptoCurrency.usdtTon,
        CryptoCurrency.usdc,
        CryptoCurrency.dai,
        CryptoCurrency.deuro,
        CryptoCurrency.pyusdEth,
      ],
      onSelected: otherPicks.add,
    ),
  );

  Future<void> openPicker(WidgetTester tester) async {
    await tester.pumpWidget(
      BlocProvider<MoneySettingsCubit>(
        create: (_) => _FakeMoneySettingsCubit(),
        child: MaterialApp(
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

    await tester.ensureVisible(rowFor(CryptoCurrency.btc));
    await tester.pumpAndSettle();
    await tester.tap(rowFor(CryptoCurrency.btc));
    await tester.pumpAndSettle();

    expect(otherPicks, [CryptoCurrency.btc]);
    expect(walletPicks, isEmpty);
    expect(find.byType(CurrencyPickerSheet), findsNothing);
    expect(sheetClosed, isTrue);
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
    await tester.tap(
      find.descendant(of: find.byType(StablecoinsPage), matching: find.text("USDT")),
    );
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
