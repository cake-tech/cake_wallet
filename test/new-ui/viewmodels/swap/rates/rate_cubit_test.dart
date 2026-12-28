import "dart:async";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/exchange_provider.dart";
import "package:cake_wallet/exchange/rate_request.dart";
import "package:cake_wallet/exchange/trade.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/provider_registry.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/rates/rate_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/exchange_limits.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/provider_rate.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_amount.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cw_core/amount/exchange_rate.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_selection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";

const _description = ExchangeProviderDescription.changeNow;

class _Provider extends Fake implements ExchangeProvider {
  @override
  ExchangeProviderDescription get description => _description;

  @override
  bool supportsConfidentialMode(ConfidentialMode mode) => mode == ConfidentialMode.standard;

  @override
  bool get supportsFixedRate => true;

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async => ProviderRate(
    provider: description,
    rate: ExchangeRate.fromAmounts(
      Money.parse("1", request.depositCurrency),
      Money.parse("2", request.payoutCurrency),
    ),
    limits: ExchangeLimits(),
  );
}

class _RegistrationProvider extends _Provider implements TransactionRegistrationExchangeProvider {
  _RegistrationProvider({required this.supportsExternalSend});

  @override
  final bool supportsExternalSend;

  @override
  bool get saveBeforeRegister => false;

  @override
  Future<Trade> registerTransaction(Trade trade, String txHash) async => trade;
}

class _CreationOnlyProvider extends _Provider implements TransactionCreationExchangeProvider {}

class _SigningProvider extends _RegistrationProvider
    implements TransactionCreationExchangeProvider {
  _SigningProvider({required super.supportsExternalSend});
}

class _Registry extends Fake implements ExchangeProviderRegistry {
  _Registry(this.provider);

  final ExchangeProvider provider;

  @override
  ExchangeProvider getProvider(ExchangeProviderDescription description) => provider;
}

class _CountingProvider extends Fake implements ExchangeProvider {
  _CountingProvider(
    this.description, {
    this.modes = const {ConfidentialMode.standard},
    this.onFetchRate,
  });

  @override
  final ExchangeProviderDescription description;

  final Set<ConfidentialMode> modes;
  final Future<ProviderRate> Function(RateRequest request)? onFetchRate;
  int fetchCalls = 0;

  @override
  bool get supportsFixedRate => true;

  @override
  bool supportsConfidentialMode(ConfidentialMode mode) => modes.contains(mode);

  @override
  Future<ProviderRate> fetchRate(RateRequest request) async {
    fetchCalls++;
    if (onFetchRate != null) {
      return onFetchRate!(request);
    }
    return _rateFor(this, request);
  }
}

class _MapRegistry extends Fake implements ExchangeProviderRegistry {
  _MapRegistry(Iterable<ExchangeProvider> providers)
    : _providers = {for (final provider in providers) provider.description: provider};

  final Map<ExchangeProviderDescription, ExchangeProvider> _providers;

  @override
  ExchangeProvider getProvider(ExchangeProviderDescription description) => _providers[description]!;
}

ProviderRate _rateFor(ExchangeProvider provider, RateRequest request) => ProviderRate(
  provider: provider.description,
  rate: ExchangeRate.fromAmounts(
    Money.parse("1", request.depositCurrency),
    Money.parse("2", request.payoutCurrency),
  ),
  limits: ExchangeLimits(),
);

void main() {
  final matrix = <({bool signing, bool external, bool supportsExternalSend, bool eligible})>[
    (signing: false, external: false, supportsExternalSend: false, eligible: true),
    (signing: false, external: false, supportsExternalSend: true, eligible: true),
    (signing: true, external: false, supportsExternalSend: false, eligible: true),
    (signing: true, external: false, supportsExternalSend: true, eligible: true),
    (signing: false, external: true, supportsExternalSend: false, eligible: false),
    (signing: false, external: true, supportsExternalSend: true, eligible: true),
    (signing: true, external: true, supportsExternalSend: false, eligible: false),
    (signing: true, external: true, supportsExternalSend: true, eligible: true),
  ];

  for (final row in matrix) {
    test(
      "signing=${row.signing} external=${row.external} supportsExternalSend=${row.supportsExternalSend} is ${row.eligible ? "eligible" : "hidden"}",
      () async {
        final provider = row.signing
            ? _SigningProvider(supportsExternalSend: row.supportsExternalSend)
            : _RegistrationProvider(supportsExternalSend: row.supportsExternalSend);
        final request = FloatingRateRequest(
          depositAmount: Money.parse("1", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.xmr,
          isExternalSend: row.external,
        );
        final cubit = RateCubit(registry: _Registry(provider));

        await cubit.fetchRates([_description], request, isExternalSend: row.external);

        expect(cubit.state, row.eligible ? isA<RatesLoaded>() : isA<RatesNotFound>());
        await cubit.close();
      },
    );
  }

  test("a provider that only builds transactions stays hidden for external sends", () async {
    for (final external in [false, true]) {
      final cubit = RateCubit(registry: _Registry(_CreationOnlyProvider()));

      await cubit.fetchRates(
        [_description],
        FloatingRateRequest(
          depositAmount: Money.parse("1", CryptoCurrency.btc),
          payoutCurrency: CryptoCurrency.xmr,
          isExternalSend: external,
        ),
        isExternalSend: external,
      );

      expect(cubit.state, external ? isA<RatesNotFound>() : isA<RatesLoaded>());
      await cubit.close();
    }
  });

  test("the swap state asks for rates with the external send and its refund address", () {
    for (final isFixedRate in [false, true]) {
      final state = SwapInputState(
        hasSwapAll: false,
        memo: "",
        depositAmount: SwapAmount(
          cryptoAmount: Money.parse("1", CryptoCurrency.btc),
          fiatAmount: Money.zero(FiatCurrency.usd),
        ),
        payoutAmount: SwapAmount(
          cryptoAmount: Money.parse("2", CryptoCurrency.xmr),
          fiatAmount: Money.zero(FiatCurrency.usd),
        ),
        source: const ExternalSwapSource("refund-address"),
        payoutAddress: null,
        isFixedRate: isFixedRate,
        availableProviders: const [],
        enabledProviders: const [],
        forceDecentralizedProviders: false,
        coinSelection: const AllCoinSelection(),
      );

      expect(state.rateRequest.isExternalSend, isTrue);
      expect(state.rateRequest.refundAddress, "refund-address");
    }
  });

  test("SwapStateWithInputs.rateRequest carries isSwapAll", () {
    final state = SwapInputState(
      hasSwapAll: true,
      memo: "",
      depositAmount: SwapAmount(
        cryptoAmount: Money.parse("1", CryptoCurrency.btc),
        fiatAmount: Money.zero(FiatCurrency.usd),
        isSwapAll: true,
      ),
      payoutAmount: SwapAmount(
        cryptoAmount: Money.parse("2", CryptoCurrency.xmr),
        fiatAmount: Money.zero(FiatCurrency.usd),
      ),
      source: const ExternalSwapSource(""),
      payoutAddress: null,
      isFixedRate: false,
      availableProviders: const [],
      enabledProviders: const [],
      forceDecentralizedProviders: false,
      coinSelection: const AllCoinSelection(),
    );

    expect(state.rateRequest.isSwapAll, isTrue);
  });

  test("standard asks every provider", () async {
    final first = _CountingProvider(
      ExchangeProviderDescription.changeNow,
      modes: const {
        ConfidentialMode.standard,
        ConfidentialMode.private,
        ConfidentialMode.zk,
      },
    );
    final second = _CountingProvider(
      ExchangeProviderDescription.swapsXyz,
      modes: const {
        ConfidentialMode.standard,
        ConfidentialMode.private,
        ConfidentialMode.zk,
      },
    );
    final cubit = RateCubit(registry: _MapRegistry([first, second]));
    final request = FloatingRateRequest(
      depositAmount: Money.parse("1", CryptoCurrency.btc),
      payoutCurrency: CryptoCurrency.xmr,
    );

    await cubit.fetchRates(
      [first.description, second.description],
      request,
      isExternalSend: false,
    );

    expect(first.fetchCalls, 1);
    expect(second.fetchCalls, 1);
    expect(cubit.state, isA<RatesLoaded>());
    await cubit.close();
  });

  for (final mode in [ConfidentialMode.private, ConfidentialMode.zk]) {
    test("${mode.name} asks only supporting providers and never calls the others", () async {
      final unsupported = _CountingProvider(
        ExchangeProviderDescription.changeNow,
        modes: const {ConfidentialMode.standard},
      );
      final supported = _CountingProvider(
        ExchangeProviderDescription.swapsXyz,
        modes: {ConfidentialMode.standard, mode},
      );
      final cubit = RateCubit(registry: _MapRegistry([unsupported, supported]));
      final request = FloatingRateRequest(
        depositAmount: Money.parse("1", CryptoCurrency.btc),
        payoutCurrency: CryptoCurrency.xmr,
        confidentialMode: mode,
      );

      await cubit.fetchRates(
        [unsupported.description, supported.description],
        request,
        isExternalSend: false,
      );

      expect(unsupported.fetchCalls, 0);
      expect(supported.fetchCalls, 1);
      expect(cubit.state, isA<RatesLoaded>());
      expect((cubit.state as RatesLoaded).request.confidentialMode, mode);
      await cubit.close();
    });
  }

  test("a late answer from an older mode is ignored once rates are cleared", () async {
    final oldCompleter = Completer<ProviderRate>();
    final provider = _CountingProvider(
      ExchangeProviderDescription.changeNow,
      modes: const {
        ConfidentialMode.standard,
        ConfidentialMode.private,
        ConfidentialMode.zk,
      },
      onFetchRate: (request) => request.confidentialMode == ConfidentialMode.standard
          ? oldCompleter.future
          : Future.value(_rateFor(_CountingProvider(ExchangeProviderDescription.changeNow), request)),
    );
    final cubit = RateCubit(registry: _MapRegistry([provider]));
    final standard = FloatingRateRequest(
      depositAmount: Money.parse("1", CryptoCurrency.btc),
      payoutCurrency: CryptoCurrency.xmr,
    );
    final oldFetch = cubit.fetchRates([provider.description], standard, isExternalSend: false);
    await Future<void>.delayed(Duration.zero);
    cubit.clear();
    expect(cubit.state, isA<RatesNotLoaded>());
    expect(cubit.state.request, isNull);
    oldCompleter.complete(_rateFor(provider, standard));
    await oldFetch;

    expect(cubit.state, isA<RatesNotLoaded>());
    expect(cubit.state.request, isNull);
    await cubit.close();
  });

  test("same-mode answers are not dropped by a newer fetch", () async {
    final completers = <Completer<ProviderRate>>[];
    final provider = _CountingProvider(
      ExchangeProviderDescription.changeNow,
      modes: const {ConfidentialMode.standard},
      onFetchRate: (request) {
        final completer = Completer<ProviderRate>();
        completers.add(completer);
        return completer.future;
      },
    );
    final cubit = RateCubit(registry: _MapRegistry([provider]));
    final request = FloatingRateRequest(
      depositAmount: Money.parse("1", CryptoCurrency.btc),
      payoutCurrency: CryptoCurrency.xmr,
    );

    final first = cubit.fetchRates([provider.description], request, isExternalSend: false);
    await Future<void>.delayed(Duration.zero);
    final second = cubit.fetchRates([provider.description], request, isExternalSend: false);
    await Future<void>.delayed(Duration.zero);
    expect(completers, hasLength(2));

    completers[0].complete(_rateFor(provider, request));
    await first;
    expect(cubit.state, isA<RatesLoaded>());

    completers[1].complete(_rateFor(provider, request));
    await second;
    expect(cubit.state, isA<RatesLoaded>());
    await cubit.close();
  });
}
