import "package:cake_wallet/core/amount_parsing_proxy.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cake_wallet/view_model/wallet_account_list/account_list_item.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" show Observable, ObservableMap, autorun, runInAction;
import "package:mocktail/mocktail.dart";

String ltr(String amount) => "\u2066$amount\u2069";

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _MockWalletInfo extends Mock implements WalletInfo {}

class _TestBalance extends Balance {
  _TestBalance(Money available, {super.status}) : super(available, Money.zero(available.currency));
}

void main() {
  late Observable<bool> showFiatIsoCode;
  late _MockSettingsStore settingsStore;
  late BalanceViewModel viewModel;

  setUp(() {
    showFiatIsoCode = Observable(false);
    settingsStore = _MockSettingsStore();
    when(() => settingsStore.showFiatIsoCode).thenAnswer((_) => showFiatIsoCode.value);
    when(() => settingsStore.fiatCurrency).thenReturn(FiatCurrency.usd);
    when(() => settingsStore.fiatApiMode).thenReturn(FiatApiMode.enabled);
    when(() => settingsStore.balanceDisplayMode).thenReturn(BalanceDisplayMode.fullBalance);
    when(() => settingsStore.languageCode).thenReturn("en");
    when(() => settingsStore.mwebAlwaysScan).thenReturn(false);

    final walletInfo = _MockWalletInfo();
    when(() => walletInfo.isShowIntroCakePayCard).thenReturn(false);
    final wallet = _MockWallet();
    when(() => wallet.type).thenReturn(WalletType.monero);
    when(() => wallet.currency).thenReturn(CryptoCurrency.xmr);
    when(() => wallet.walletInfo).thenReturn(walletInfo);
    when(() => wallet.balance).thenReturn(
      ObservableMap.of({CryptoCurrency.xmr: _TestBalance(Money.parse("2", CryptoCurrency.xmr))}),
    );

    final appStore = _MockAppStore();
    when(() => appStore.wallet).thenReturn(wallet);
    when(
      () => appStore.amountParsingProxy,
    ).thenReturn(const AmountParsingProxy(BitcoinAmountDisplayMode.bitcoin));

    viewModel = BalanceViewModel(
      appStore: appStore,
      settingsStore: settingsStore,
      fiatConversionStore: FiatConversionStore(settingsStore)..prices[CryptoCurrency.xmr] = 150,
    );
  });

  String fiatBalance() => viewModel.balances[CryptoCurrency.xmr]!.fiatAvailableBalance;

  test("distinguishes a failed first lookup from a confirmed zero", () {
    const token = CryptoCurrency.usdttrc20;
    final zero = Money.zero(token);
    viewModel.fiatConversionStore.prices[token] = 1;
    viewModel.wallet.balance[token] = _TestBalance(zero, status: BalanceStatus.unknown);

    final missing = viewModel.balances[token]!;
    expect(missing.availableBalance, "—");
    expect(missing.fiatAvailableBalance, isEmpty);

    viewModel.wallet.balance[token] = _TestBalance(zero);
    expect(viewModel.balances[token]!.fiatAvailableBalance, ltr(r"$0.00"));
  });

  test("fiat balances follow the currency format setting", () {
    final shown = <String>[];
    final dispose = autorun((_) => shown.add(fiatBalance()));
    addTearDown(dispose);

    runInAction(() => showFiatIsoCode.value = true);

    expect(shown, [ltr(r"$300.00"), ltr("USD 300.00")]);
  });
}
