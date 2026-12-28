import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/core/amount_parsing_proxy.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/entities/fiat_value_mode.dart";
import "package:cake_wallet/entities/transaction_description.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cake_wallet/view_model/transaction_details_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:hive/hive.dart";
import "package:intl/date_symbol_data_local.dart";
import "package:mobx/mobx.dart" show ObservableMap;
import "package:mocktail/mocktail.dart";

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockFiatConversionStore extends Mock implements FiatConversionStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _MockWalletAddresses extends Mock implements WalletAddresses {}

class _MockDescriptionBox extends Mock implements Box<TransactionDescription> {}

class _MockSendViewModel extends Mock implements SendViewModel {}

class _MockEvm extends Mock implements EVM {}

class _BitcoinWithoutFeeBumping extends CWBitcoin {
  @override
  Future<String?> canReplaceByFee(Object wallet, Object transactionInfo) async => null;
}

class _Transaction extends TransactionInfo {
  _Transaction(Money amount, Money fee, {bool isLightning = false}) {
    id = "payment-id";
    this.amount = amount;
    this.fee = fee;
    direction = TransactionDirection.outgoing;
    isPending = false;
    date = DateTime.utc(2024, 3, 5, 13);
    confirmations = 10;
    additionalInfo = {"isLightning": isLightning};
  }
}

void main() {
  final usdc = Erc20Token(
    name: "USD Coin",
    symbol: "USDC",
    contractAddress: "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48",
    decimal: 6,
  );

  late _MockSettingsStore settings;
  late _MockWallet wallet;
  late _MockFiatConversionStore fiatConversionStore;

  setUpAll(() async {
    await initializeDateFormatting("en");
    S.current = const S();
  });

  setUp(() {
    final appBitcoin = bitcoin;
    final appEvm = evm;
    bitcoin = _BitcoinWithoutFeeBumping();
    addTearDown(() {
      bitcoin = appBitcoin;
      evm = appEvm;
    });

    settings = _MockSettingsStore();
    when(() => settings.shouldSaveRecipientAddress).thenReturn(false);
    when(() => settings.languageCode).thenReturn("en");
    when(() => settings.fiatCurrency).thenReturn(FiatCurrency.usd);
    when(() => settings.showFiatIsoCode).thenReturn(false);
    when(() => settings.fiatApiMode).thenReturn(FiatApiMode.enabled);
    when(() => settings.fiatValueMode).thenReturn(FiatValueMode.historical);

    final addresses = _MockWalletAddresses();
    when(() => addresses.primaryAddress).thenReturn("primary");
    wallet = _MockWallet();
    when(() => wallet.type).thenReturn(WalletType.bitcoin);
    when(() => wallet.currency).thenReturn(CryptoCurrency.btc);
    when(() => wallet.walletAddresses).thenReturn(addresses);

    fiatConversionStore = _MockFiatConversionStore();
  });

  void priceOf(CryptoCurrency crypto, {required double atTheTime, required double today}) {
    when(
      () => fiatConversionStore.historicalPrice(crypto, DateTime.utc(2024, 3, 5, 13)),
    ).thenReturn(atTheTime);
    when(() => fiatConversionStore.prices).thenReturn(ObservableMap.of({crypto: today}));
  }

  TransactionDetailsViewModel viewModelFor(_Transaction transaction) {
    final appStore = _MockAppStore();
    final descriptions = _MockDescriptionBox();
    when(() => appStore.settingsStore).thenReturn(settings);
    when(
      () => appStore.amountParsingProxy,
    ).thenReturn(const AmountParsingProxy(BitcoinAmountDisplayMode.satoshiForLightning));
    when(() => descriptions.values).thenReturn(<TransactionDescription>[]);

    return TransactionDetailsViewModel(
      transactionInfo: transaction,
      transactionDescriptionBox: descriptions,
      wallet: wallet,
      appStore: appStore,
      fiatConversionStore: fiatConversionStore,
      sendViewModel: _MockSendViewModel(),
    );
  }

  test("values a transaction at the price of its time and at the price of today", () {
    priceOf(CryptoCurrency.btc, atTheTime: 40000, today: 60000);
    final viewModel = viewModelFor(
      _Transaction(
        Money.parse("0.5", CryptoCurrency.btc),
        Money.parse("0.0001", CryptoCurrency.btc),
      ),
    );

    expect(viewModel.fiatAmount(FiatValueMode.historical), contains("20,000.00"));
    expect(viewModel.fiatAmount(FiatValueMode.current), contains("30,000.00"));
  });

  test("values a Lightning payment at the price of Bitcoin", () {
    priceOf(CryptoCurrency.btc, atTheTime: 40000, today: 60000);
    final viewModel = viewModelFor(
      _Transaction(
        Money.parse("0.5", CryptoCurrency.btcln),
        Money.parse("0.0001", CryptoCurrency.btcln),
        isLightning: true,
      ),
    );

    expect(viewModel.fiatAmount(FiatValueMode.historical), contains("20,000.00"));
    expect(viewModel.fiatAmount(FiatValueMode.current), contains("30,000.00"));
  });

  test("values the fee of a token transfer at the price of the coin it is paid in", () {
    final mockEvm = _MockEvm();
    evm = mockEvm;
    when(() => wallet.type).thenReturn(WalletType.ethereum);
    when(() => wallet.currency).thenReturn(CryptoCurrency.eth);
    final transfer = _Transaction(
      Money.parse("25", usdc),
      Money.parse("0.001", CryptoCurrency.eth),
    );
    when(() => mockEvm.assetOfTransaction(wallet, transfer)).thenReturn(usdc);
    when(
      () => fiatConversionStore.historicalPrice(CryptoCurrency.eth, transfer.date),
    ).thenReturn(2000);

    expect(viewModelFor(transfer).feeFiatAmount, contains("2.00"));
  });

  test("has no value when the price of the asset is missing", () {
    when(() => fiatConversionStore.prices).thenReturn(ObservableMap.of({CryptoCurrency.btc: 0}));
    final viewModel = viewModelFor(
      _Transaction(
        Money.parse("0.5", CryptoCurrency.btc),
        Money.parse("0.0001", CryptoCurrency.btc),
      ),
    );

    expect(viewModel.fiatAmount(FiatValueMode.current), isNull);
    expect(viewModel.currentPriceDescription, isNull);
  });

  test("has no value while the fiat API is off", () {
    priceOf(CryptoCurrency.btc, atTheTime: 40000, today: 60000);
    when(() => settings.fiatApiMode).thenReturn(FiatApiMode.disabled);
    final viewModel = viewModelFor(
      _Transaction(
        Money.parse("0.5", CryptoCurrency.btc),
        Money.parse("0.0001", CryptoCurrency.btc),
      ),
    );

    expect(viewModel.fiatAmount(FiatValueMode.current), isNull);
  });
}
