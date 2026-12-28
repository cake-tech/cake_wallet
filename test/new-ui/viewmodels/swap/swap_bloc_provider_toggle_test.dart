import "package:cake_wallet/core/address_resolver/address_resolver_service.dart";
import "package:cake_wallet/core/trade_monitor.dart";
import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/new-ui/services/transaction_service.dart";
import "package:cake_wallet/new-ui/services/wallet_switch_service.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/currency_provider.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/provider_registry.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/rates/rate_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/swap_address_resolver.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/trade_creator.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/fees_helper.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockFeesHelper extends Mock implements FeesHelper {}

class _MockTradeCreator extends Mock implements TradeCreator {}

class _MockAddressResolver extends Mock implements SwapAddressResolver {}

class _MockAddressResolverService extends Mock implements AddressResolverService {}

class _MockTransactionService extends Mock implements TransactionService {}

class _MockTradeMonitor extends Mock implements TradeMonitor {}

class _MockWalletSwitchService extends Mock implements WalletSwitchService {}

class _MockCurrencyStore extends Mock implements SwapCurrencyStore {}

class _MockAmountFactory extends Mock implements SwapAmountFactory {}

class _MockRegistry extends Mock implements ExchangeProviderRegistry {}

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock implements WalletBase {}

class _MockWalletInfo extends Mock implements WalletInfo {}

class _StandardProvider extends Fake implements ExchangeProvider {
  @override
  bool supportsConfidentialMode(ConfidentialMode mode) => mode == ConfidentialMode.standard;
}

class _RecordingRateCubit extends RateCubit {
  _RecordingRateCubit({required super.registry});

  final queried = <List<ExchangeProviderDescription>>[];

  @override
  Future<void> fetchRates(
    List<ExchangeProviderDescription> providers,
    RateRequest request, {
    required bool isExternalSend,
    bool isSwapAll = false,
  }) async {
    queried.add(providers);
    emit(RatesNotFound(request));
  }
}

const _picked = ExchangeProviderDescription.changeNow;
const _other = ExchangeProviderDescription.swapsXyz;

void main() {
  setUpAll(() {
    registerFallbackValue(ExchangeProviderDescription.changeNow);
  });

  late _RecordingRateCubit rates;
  late SwapBloc bloc;

  setUp(() async {
    final registry = _MockRegistry();
    when(() => registry.allProviders).thenReturn([_picked, _other]);
    when(() => registry.enabledProviders).thenReturn([_picked, _other]);
    when(() => registry.updateProviders(any())).thenAnswer((_) async {});
    when(() => registry.getProvider(any())).thenReturn(_StandardProvider());

    final wallet = _MockWallet();
    when(() => wallet.currency).thenReturn(CryptoCurrency.btc);
    when(() => wallet.walletInfo).thenReturn(_MockWalletInfo());
    final settings = _MockSettingsStore();
    when(() => settings.fiatCurrency).thenReturn(FiatCurrency.usd);
    when(() => settings.forceDecentralizedExchanges).thenReturn(false);
    when(() => settings.confidentialMode).thenReturn(ConfidentialMode.standard);
    final appStore = _MockAppStore();
    when(() => appStore.wallet).thenReturn(wallet);
    when(() => appStore.settingsStore).thenReturn(settings);

    final amounts = _MockAmountFactory();
    when(() => amounts.hasSwapAll).thenReturn(false);
    final fees = _MockFeesHelper();
    when(() => fees.isLowFee).thenReturn(false);

    rates = _RecordingRateCubit(registry: registry);
    bloc = SwapBloc(
      feesHelper: fees,
      creator: _MockTradeCreator(),
      addressResolver: _MockAddressResolver(),
      addressResolverService: _MockAddressResolverService(),
      transactionService: _MockTransactionService(),
      tradeMonitor: _MockTradeMonitor(),
      walletSwitchService: _MockWalletSwitchService(),
      rateCubit: rates,
      currencyStore: _MockCurrencyStore(),
      amountFactory: amounts,
      registry: registry,
      appStore: appStore,
    );
    await pumpEventQueue();
    bloc.add(const ForcedProviderSelected(_picked));
    await pumpEventQueue();
    expect(rates.queried.last, [_picked]);
  });

  tearDown(() async {
    await bloc.close();
    await rates.close();
  });

  test("disabling the picked provider unpicks it and quotes the enabled ones", () async {
    bloc.add(const ProviderToggled(_picked));
    await pumpEventQueue();

    final state = bloc.state as SwapInputState;
    expect(state.forcedProvider, isNull);
    expect(state.usableProviders, [_other]);
    expect(rates.queried.last, [_other]);
  });

  test("disabling another provider keeps the picked one", () async {
    bloc.add(const ProviderToggled(_other));
    await pumpEventQueue();

    final state = bloc.state as SwapInputState;
    expect(state.forcedProvider, _picked);
    expect(state.usableProviders, [_picked]);
  });
}
