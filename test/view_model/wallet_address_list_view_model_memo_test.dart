import "package:cake_wallet/core/amount_parsing_proxy.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_list_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockAppStore extends Mock implements AppStore {}

class _MockFiatConversionStore extends Mock implements FiatConversionStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _MockWalletAddresses extends Mock implements WalletAddresses {}

class _MockWalletInfo extends Mock implements WalletInfo {}

class _FakePaymentUri extends Fake implements PaymentURI {}

void main() {
  late _MockWalletAddresses addresses;

  WalletAddressListViewModel createViewModel(WalletType type, CryptoCurrency currency) {
    final appStore = _MockAppStore();
    final wallet = _MockWallet();
    final walletInfo = _MockWalletInfo();
    addresses = _MockWalletAddresses();
    when(() => appStore.wallet).thenReturn(wallet);
    when(() => appStore.amountParsingProxy)
        .thenReturn(const AmountParsingProxy(BitcoinAmountDisplayMode.bitcoin));
    when(() => wallet.type).thenReturn(type);
    when(() => wallet.currency).thenReturn(currency);
    when(() => wallet.walletAddresses).thenReturn(addresses);
    when(() => wallet.isEnabledAutoGenerateSubaddress).thenReturn(false);
    when(() => addresses.walletInfo).thenReturn(walletInfo);
    when(() => addresses.hiddenAddresses).thenReturn({});
    when(() => walletInfo.addressPageType).thenReturn(null);
    when(() => addresses.getPaymentRequestUri(any(), description: any(named: "description")))
        .thenAnswer((_) async => _FakePaymentUri());
    return WalletAddressListViewModel(
      appStore: appStore,
      fiatConversionStore: _MockFiatConversionStore(),
    );
  }

  WalletAddressListViewModel createLightningViewModel() =>
      createViewModel(WalletType.bitcoin, CryptoCurrency.btc)
        ..setTokenCurrency(CryptoCurrency.btcln);

  test("a Lightning invoice is requested with the memo, trimmed", () {
    final viewModel = createLightningViewModel();

    viewModel.changeAmount(Money.parse("0.0001", CryptoCurrency.btcln), memo: "  Dinner  ");

    verify(() => addresses.getPaymentRequestUri("0.0001", description: "Dinner")).called(1);
    expect(viewModel.lightningMemo, "Dinner");
  });

  test("without a memo the invoice gets an empty description", () {
    final viewModel = createLightningViewModel()..changeAmount(Money.parse("0.0001", CryptoCurrency.btcln), memo: "Dinner");

    viewModel.changeAmount(Money.parse("0.0002", CryptoCurrency.btcln));

    verify(() => addresses.getPaymentRequestUri("0.0002", description: "")).called(1);
    expect(viewModel.lightningMemo, isEmpty);
  });

  test("other wallets request no invoice and keep no memo", () {
    final viewModel = createViewModel(WalletType.litecoin, CryptoCurrency.ltc);

    viewModel.changeAmount(Money.parse("0.0001", CryptoCurrency.ltc), memo: "Dinner");

    verifyNever(
      () => addresses.getPaymentRequestUri(any(), description: any(named: "description")),
    );
    expect(viewModel.lightningMemo, isEmpty);
  });
}
