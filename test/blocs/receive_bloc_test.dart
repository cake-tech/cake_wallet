import "dart:async";

import "package:bloc_test/bloc_test.dart";
import "package:cake_wallet/core/address_service.dart";
import "package:cake_wallet/core/fiat_rate_service.dart";
import "package:cake_wallet/entities/auto_generate_subaddress_status.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/viewmodels/receive/receive_bloc.dart";
import "package:cw_core/address_entry.dart";
import "package:cw_core/address_generation_wallet.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/receive_page_option.dart";
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" as mobx;
import "package:mocktail/mocktail.dart";

class _MockAddressService extends Mock implements AddressService {}

class _MockFiatRateService extends Mock implements FiatRateService {}

class _FakeCryptoCurrency extends Fake implements CryptoCurrency {}

class _FakeFiatCurrency extends Fake implements FiatCurrency {}

class _FakeMoney extends Fake implements Money {}

class _FakeCurrency extends Fake implements Currency {}

class _MockWallet extends Mock implements WalletBase {}

class _MockGeneratingWallet extends Mock implements WalletBase, AddressGenerationWallet {}

class _MockWalletAddresses extends Mock implements WalletAddresses {}

class _MockWalletInfo extends Mock implements WalletInfo {}

class _Option implements ReceivePageOption {
  const _Option(this.value, {this.canRotateAddress = true});

  @override
  final String value;
  @override
  String? get iconPath => null;
  @override
  String? get description => null;
  @override
  bool get isCommon => false;
  @override
  bool get addAddressWord => false;
  @override
  final bool canRotateAddress;
}

const _defaultType = _Option("default-type");
const _otherType = _Option("other-type");
const _staticType = _Option("static-type", canRotateAddress: false);

const _btcAddress = AddressEntry(address: "bc1qtestaddress", label: "Savings");
final _btcUri = BitcoinURI(address: _btcAddress.address, amount: "");
final _lightningUri = LightningPaymentRequest(
  address: "user@cake.cash",
  amount: "",
  lnURL: "lnurl1",
);
final _invoiceUri = LightningPaymentRequest(
  address: "user@cake.cash",
  amount: "0.0001",
  lnURL: "lnurl1",
  bolt11Invoice: "lnbc1invoice",
);

void main() {
  setUpAll(() {
    registerFallbackValue(_defaultType);
    registerFallbackValue(_FakeCryptoCurrency());
    registerFallbackValue(_FakeFiatCurrency());
    registerFallbackValue(_FakeMoney());
    registerFallbackValue(_FakeCurrency());
    registerFallbackValue(_btcAddress);
    registerFallbackValue(_MockWallet());
  });

  late _MockAddressService addressService;
  late _MockFiatRateService fiatRateService;
  late StreamController<FiatCurrency> rateChangesController;
  late StreamController<void> payjoinController;
  late StreamController<void> addressController;
  late WalletBase wallet;
  late _MockWalletAddresses walletAddresses;
  late _MockWalletInfo walletInfo;

  ReceiveBloc buildBloc({CryptoCurrency? initialToken, ReceivePageOption? initialAddressType}) =>
      ReceiveBloc(
        wallet: wallet,
        addressService: addressService,
        fiatRateService: fiatRateService,
        initialToken: initialToken,
        initialAddressType: initialAddressType,
      )..add(const Init());

  void stubPaymentUri(PaymentURI uri) => when(
    () => walletAddresses.paymentUriFor(any(), any(), token: any(named: "token")),
  ).thenReturn(uri);

  void stubInvoice() => when(
    () =>
        walletAddresses.paymentRequestUriFor(any(), any(), description: any(named: "description")),
  ).thenAnswer((_) async => _invoiceUri);

  void wireDefaults({
    WalletType walletType = WalletType.bitcoin,
    CryptoCurrency? walletCurrency,
    List<CryptoCurrency> receivableTokens = const [],
    bool isInfoboxDismissed = false,
    List<ReceivePageOption> options = const [_defaultType, _otherType, _staticType],
    List<AddressGroup> addressGroups = const [],
    String currentAddress = "bc1qtestaddress",
    bool canGenerate = false,
    PaymentURI? initialUri,
    bool isAutoGenerateSubaddress = false,
    String latestAddress = "",
  }) {
    walletInfo = _MockWalletInfo();
    when(() => walletInfo.receiveInfoboxDismissed).thenReturn(isInfoboxDismissed);
    when(walletInfo.save).thenAnswer((_) async => 0);

    walletAddresses = _MockWalletAddresses();
    when(() => walletAddresses.defaultAddressType).thenReturn(_defaultType);
    when(() => walletAddresses.addressListFor(any())).thenReturn(addressGroups);
    when(() => walletAddresses.addressFor(any())).thenReturn(currentAddress);
    when(() => walletAddresses.latestAddress).thenReturn(latestAddress);

    final WalletBase mockWallet = canGenerate ? _MockGeneratingWallet() : _MockWallet();
    when(() => mockWallet.type).thenReturn(walletType);
    when(() => mockWallet.currency).thenReturn(walletCurrency ?? CryptoCurrency.btc);
    when(() => mockWallet.walletInfo).thenReturn(walletInfo);
    when(() => mockWallet.walletAddresses).thenReturn(walletAddresses);
    when(() => mockWallet.addressTypeOptions).thenReturn(options);
    when(() => mockWallet.isEnabledAutoGenerateSubaddress).thenReturn(isAutoGenerateSubaddress);
    when(() => mockWallet.balance).thenReturn(
      mobx.ObservableMap<CryptoCurrency, Balance>.of({
        for (final token in receivableTokens) token: _FakeBalance(),
      }),
    );
    wallet = mockWallet;

    when(
      () => addressService.autoGenerateSubaddressStatus,
    ).thenReturn(AutoGenerateSubaddressStatus.disabled);
    stubPaymentUri(initialUri ?? _btcUri);
    when(
      () => addressService.payjoinEndpointChanges(any()),
    ).thenAnswer((_) => payjoinController.stream);
    when(
      () => addressService.addressChanges(any(), any()),
    ).thenAnswer((_) => addressController.stream);
    when(() => addressService.ensurePayjoinSession(any(), any())).thenAnswer((_) async {});

    when(() => fiatRateService.currentFiat).thenReturn(FiatCurrency.usd);
    when(() => fiatRateService.rateChanges).thenAnswer((_) => rateChangesController.stream);
    when(() => fiatRateService.ensureRateFor(any(), any())).thenAnswer((_) async {});
  }

  setUp(() {
    addressService = _MockAddressService();
    fiatRateService = _MockFiatRateService();
    rateChangesController = StreamController<FiatCurrency>.broadcast();
    payjoinController = StreamController<void>.broadcast();
    addressController = StreamController<void>.broadcast();
  });

  tearDown(() async {
    await rateChangesController.close();
    await payjoinController.close();
    await addressController.close();
  });

  group("initialization", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "emits Loading then Loaded on init",
      setUp: wireDefaults,
      build: buildBloc,
      expect: () => [isA<ReceiveLoading>(), isA<ReceiveLoaded>()],
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "moves the wallet to its latest address on open when auto-generate is on",
      setUp: () => wireDefaults(isAutoGenerateSubaddress: true, latestAddress: "bc1qlatest"),
      build: buildBloc,
      verify: (_) {
        verify(() => walletAddresses.address = "bc1qlatest").called(1);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "leaves the wallet address alone on open when auto-generate is off",
      setUp: () => wireDefaults(latestAddress: "bc1qlatest"),
      build: buildBloc,
      verify: (_) {
        verifyNever(() => walletAddresses.address = any());
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "leaves the wallet address alone on open when there is no latest address",
      setUp: () => wireDefaults(isAutoGenerateSubaddress: true),
      build: buildBloc,
      verify: (_) {
        verifyNever(() => walletAddresses.address = any());
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "opens on the wallet's default type when none is requested",
      setUp: wireDefaults,
      build: buildBloc,
      verify: (bloc) {
        expect((bloc.state as ReceiveLoaded).addressType, _defaultType);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "opens on the requested type when the wallet offers it",
      setUp: wireDefaults,
      build: () => buildBloc(initialAddressType: _otherType),
      verify: (bloc) {
        expect((bloc.state as ReceiveLoaded).addressType, _otherType);
        verify(() => walletAddresses.addressFor(_otherType)).called(1);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "falls back to the default type when the requested one is not offered",
      setUp: () => wireDefaults(options: const [_defaultType]),
      build: () => buildBloc(initialAddressType: _otherType),
      verify: (bloc) {
        expect((bloc.state as ReceiveLoaded).addressType, _defaultType);
      },
    );

    test("tells the user once when the requested type is not offered", () async {
      wireDefaults(options: const [_defaultType]);
      final bloc = ReceiveBloc(
        wallet: wallet,
        addressService: addressService,
        fiatRateService: fiatRateService,
        initialAddressType: _otherType,
      );
      final presented = <ReceivePresentation>[];
      final sub = bloc.presentation.listen(presented.add);

      bloc.add(const Init());
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(presented, hasLength(1));
      final unavailable = presented.single as ReceiveAddressTypeUnavailable;
      expect(unavailable.requested, _otherType);
      expect(unavailable.shown, _defaultType);

      await sub.cancel();
      await bloc.close();
    });

    test("says nothing when the requested type is offered", () async {
      wireDefaults();
      final bloc = ReceiveBloc(
        wallet: wallet,
        addressService: addressService,
        fiatRateService: fiatRateService,
        initialAddressType: _otherType,
      );
      final presented = <ReceivePresentation>[];
      final sub = bloc.presentation.listen(presented.add);

      bloc.add(const Init());
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(presented, isEmpty);

      await sub.cancel();
      await bloc.close();
    });

    blocTest<ReceiveBloc, ReceiveState>(
      "opening on a Lightning type receives in BTCLN",
      setUp: () => wireDefaults(initialUri: _lightningUri),
      build: () => buildBloc(initialAddressType: _otherType),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.cryptoCurrency, CryptoCurrency.btcln);
        expect(state.isLightning, isTrue);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "a BTCLN token without a Lightning URI falls back to the wallet currency",
      setUp: wireDefaults,
      build: () => buildBloc(initialToken: CryptoCurrency.btcln),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.cryptoCurrency, CryptoCurrency.btc);
        expect(state.isLightning, isFalse);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "carries tokenCurrency when initialToken differs from wallet currency",
      setUp: () => wireDefaults(walletCurrency: CryptoCurrency.eth),
      build: () => buildBloc(initialToken: CryptoCurrency.usdc),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(bloc.selectedToken(state), CryptoCurrency.usdc);
        expect(state.inputCurrency, CryptoCurrency.usdc);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "null tokenCurrency when initialToken equals wallet currency",
      setUp: () => wireDefaults(walletCurrency: CryptoCurrency.btc),
      build: () => buildBloc(initialToken: CryptoCurrency.btc),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(bloc.selectedToken(state), isNull);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "emits Failure when the wallet address list throws during init",
      setUp: () {
        wireDefaults();
        when(() => walletAddresses.addressListFor(any())).thenThrow(Exception("boom"));
      },
      build: buildBloc,
      expect: () => [isA<ReceiveLoading>(), isA<ReceiveFailure>()],
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "picks the list entry of the current address, label included",
      setUp: () => wireDefaults(
        addressGroups: const [
          AddressGroup(
            entries: [
              AddressEntry(address: "bc1qother"),
              _btcAddress,
            ],
          ),
        ],
      ),
      build: buildBloc,
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.addressEntry.address, "bc1qtestaddress");
        expect(state.addressEntry.label, "Savings");
      },
    );
  });

  group("address list and rotation flags", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "an empty list hides the list and rotation",
      setUp: () => wireDefaults(canGenerate: true),
      build: buildBloc,
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.hasAddressList, isFalse);
        expect(state.hasAddressRotation, isFalse);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "a list on a wallet that can't generate shows the list without rotation",
      setUp: () => wireDefaults(
        addressGroups: const [
          AddressGroup(entries: [_btcAddress]),
        ],
      ),
      build: buildBloc,
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(bloc.canGenerateAddresses, isFalse);
        expect(state.hasAddressList, isTrue);
        expect(state.hasAddressRotation, isFalse);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "a list on a generating wallet shows rotation for a rotating type",
      setUp: () => wireDefaults(
        canGenerate: true,
        addressGroups: const [
          AddressGroup(entries: [_btcAddress]),
        ],
      ),
      build: buildBloc,
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.hasAddressList, isTrue);
        expect(state.hasAddressRotation, isTrue);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "a type that can't rotate hides rotation",
      setUp: () => wireDefaults(
        canGenerate: true,
        addressGroups: const [
          AddressGroup(entries: [_btcAddress]),
        ],
      ),
      build: () => buildBloc(initialAddressType: _staticType),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.hasAddressList, isTrue);
        expect(state.hasAddressRotation, isFalse);
      },
    );
  });

  group("amount changes", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "sets crypto amount and computes fiat equivalent",
      setUp: () {
        wireDefaults();
        when(
          () => fiatRateService.convert(any(), any()),
        ).thenReturn(Money.parse("50000.00", FiatCurrency.usd));
      },
      build: buildBloc,
      act: (bloc) => bloc.add(AmountChanged(Money.parse("1.0", CryptoCurrency.btc))),
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.requestedAmount, isNotNull);
        expect(state.fiatEquivalent, isNotNull);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "clears amounts when amount is null",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) => bloc.add(const AmountChanged(null)),
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.requestedAmount, isNull);
        expect(state.fiatEquivalent, isNull);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "clearing the amount rebuilds the URI without the previous amount",
      setUp: () {
        wireDefaults();
        when(() => fiatRateService.convert(any(), any())).thenReturn(null);
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(AmountChanged(Money.parse("1.0", CryptoCurrency.btc)));
        await Future.delayed(const Duration(milliseconds: 20));
        bloc.add(const AmountChanged(null));
        await Future.delayed(const Duration(milliseconds: 20));
      },
      verify: (_) {
        final amounts = verify(
          () => walletAddresses.paymentUriFor(any(), captureAny(), token: any(named: "token")),
        ).captured;
        expect(amounts.last, "");
      },
    );

    // Regression: satoshiForLightning display mode + lightning token used to
    // multiply the amount by 10^8 per modal round-trip. The modal parses sats
    // input against BTCLN; the bloc must keep the base-unit amount as it is.
    blocTest<ReceiveBloc, ReceiveState>(
      "amount denominated in BTCLN keeps its base units",
      setUp: () {
        wireDefaults(initialUri: _lightningUri);
        stubInvoice();
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(AmountChanged(Money.tryParse("1235", CryptoCurrency.btcln, isBaseUnit: true))),
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.requestedAmount, Money(BigInt.from(1235), CryptoCurrency.btcln));
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "rapid changes end in the state for the last input (restartable)",
      setUp: () {
        wireDefaults();
        when(
          () => fiatRateService.convert(any(), any()),
        ).thenReturn(Money.parse("0.00", FiatCurrency.usd));
      },
      build: buildBloc,
      act: (bloc) {
        bloc
          ..add(AmountChanged(Money.parse("1.0", CryptoCurrency.btc)))
          ..add(AmountChanged(Money.parse("2.0", CryptoCurrency.btc)))
          ..add(AmountChanged(Money.parse("3.0", CryptoCurrency.btc)));
      },
      wait: const Duration(milliseconds: 100),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.requestedAmount, Money.parse("3.0", CryptoCurrency.btc));
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "a fiat amount is converted to crypto via FiatRateService",
      setUp: () {
        wireDefaults();
        when(
          () => fiatRateService.convert(any(), any()),
        ).thenReturn(Money.parse("0.5", CryptoCurrency.btc));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const InputCurrencySelected(FiatCurrency.usd));
        await Future.delayed(const Duration(milliseconds: 30));
        bloc.add(AmountChanged(Money.parse("100", FiatCurrency.usd)));
        await Future.delayed(const Duration(milliseconds: 30));
      },
      verify: (_) {
        verify(() => fiatRateService.convert(any(), CryptoCurrency.btc)).called(greaterThan(0));
      },
    );
  });

  group("lightning memo", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "a Lightning invoice is requested with the memo, trimmed",
      setUp: () {
        wireDefaults(initialUri: _lightningUri);
        stubInvoice();
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(AmountChanged(Money.parse("0.0001", CryptoCurrency.btcln), memo: "  Dinner  ")),
      wait: const Duration(milliseconds: 20),
      verify: (bloc) {
        verify(
          () => walletAddresses.paymentRequestUriFor(any(), "0.0001", description: "Dinner"),
        ).called(1);
        expect((bloc.state as ReceiveLoaded).lightningMemo, "Dinner");
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "without a memo the next invoice gets an empty description",
      setUp: () {
        wireDefaults(initialUri: _lightningUri);
        stubInvoice();
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(AmountChanged(Money.parse("0.0001", CryptoCurrency.btcln), memo: "Dinner"));
        await Future.delayed(const Duration(milliseconds: 20));
        bloc.add(AmountChanged(Money.parse("0.0002", CryptoCurrency.btcln)));
        await Future.delayed(const Duration(milliseconds: 20));
      },
      verify: (bloc) {
        verify(
          () => walletAddresses.paymentRequestUriFor(any(), "0.0002", description: ""),
        ).called(1);
        expect((bloc.state as ReceiveLoaded).lightningMemo, isEmpty);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "other address types request no invoice and keep no memo",
      setUp: () {
        wireDefaults();
        when(() => fiatRateService.convert(any(), any())).thenReturn(null);
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(AmountChanged(Money.parse("0.0001", CryptoCurrency.btc), memo: "Dinner")),
      wait: const Duration(milliseconds: 20),
      verify: (bloc) {
        verifyNever(
          () => walletAddresses.paymentRequestUriFor(
            any(),
            any(),
            description: any(named: "description"),
          ),
        );
        expect((bloc.state as ReceiveLoaded).lightningMemo, isEmpty);
      },
    );
  });

  group("lightning invoice", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "a request that comes back without an invoice is reported and the amount cleared",
      setUp: () {
        wireDefaults(initialUri: _lightningUri);
        when(
          () => walletAddresses.paymentRequestUriFor(
            any(),
            any(),
            description: any(named: "description"),
          ),
        ).thenAnswer((_) async => _lightningUri);
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(AmountChanged(Money.parse("0.0001", CryptoCurrency.btcln)));
        await Future.delayed(const Duration(milliseconds: 20));
      },
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.requestedAmount, isNull);
        expect(state.isFetchingInvoice, isFalse);
      },
    );

    test("a request without an invoice tells the user", () async {
      wireDefaults(initialUri: _lightningUri);
      when(
        () => walletAddresses.paymentRequestUriFor(
          any(),
          any(),
          description: any(named: "description"),
        ),
      ).thenAnswer((_) async => _lightningUri);

      final bloc = buildBloc();
      final presented = <ReceivePresentation>[];
      final sub = bloc.presentation.listen(presented.add);
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(Money.parse("0.0001", CryptoCurrency.btcln)));
      await Future.delayed(const Duration(milliseconds: 20));
      await sub.cancel();
      await bloc.close();

      expect(presented, [isA<ReceiveInvoiceFetchFailed>()]);
    });

    test("a fiat amount without a rate stops a pending invoice", () async {
      wireDefaults(initialUri: _lightningUri);
      when(
        () => walletAddresses.paymentRequestUriFor(
          any(),
          any(),
          description: any(named: "description"),
        ),
      ).thenAnswer((_) => Completer<PaymentURI>().future);
      when(() => fiatRateService.convert(any(), any())).thenReturn(null);

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(Money.parse("0.0001", CryptoCurrency.btcln)));
      await Future.delayed(const Duration(milliseconds: 10));
      expect((bloc.state as ReceiveLoaded).isFetchingInvoice, isTrue);

      bloc.add(AmountChanged(Money.parse("10", FiatCurrency.usd)));
      await Future.delayed(const Duration(milliseconds: 10));
      await bloc.close();

      expect((bloc.state as ReceiveLoaded).isFetchingInvoice, isFalse);
    });
  });

  group("payjoin session", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "is opened for the type on screen, on open and after a type change",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        verify(() => addressService.ensurePayjoinSession(wallet, _defaultType)).called(1);
        bloc.add(const AddressTypeSelected(_otherType));
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (_) {
        verify(() => addressService.ensurePayjoinSession(wallet, _otherType)).called(1);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "is opened once for the new address after a rotation",
      setUp: () {
        wireDefaults(canGenerate: true);
        when(
          () => (wallet as AddressGenerationWallet).generateNewAddress(
            any(),
            setAsActive: any(named: "setAsActive"),
          ),
        ).thenAnswer((_) async => "bc1qnew");
      },
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        clearInteractions(addressService);
        bloc.add(const AddressRotated());
        await Future.delayed(const Duration(milliseconds: 10));
        addressController.add(null);
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (_) {
        verify(() => addressService.ensurePayjoinSession(wallet, _defaultType)).called(1);
      },
    );
  });

  group("token preset", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "sets tokenCurrency and rebuilds URI",
      setUp: () => wireDefaults(
        walletCurrency: CryptoCurrency.eth,
        receivableTokens: const [CryptoCurrency.usdc],
      ),
      build: buildBloc,
      act: (bloc) => bloc.add(const TokenSelected(CryptoCurrency.usdc)),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(bloc.selectedToken(state), CryptoCurrency.usdc);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "ignores a token the wallet does not hold",
      setUp: () => wireDefaults(walletCurrency: CryptoCurrency.eth),
      build: buildBloc,
      act: (bloc) => bloc.add(const TokenSelected(CryptoCurrency.usdc)),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(bloc.selectedToken(state), isNull);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "clears tokenCurrency when preset matches walletCurrency",
      setUp: () => wireDefaults(walletCurrency: CryptoCurrency.eth),
      build: () => buildBloc(initialToken: CryptoCurrency.usdc),
      act: (bloc) => bloc.add(const TokenSelected(CryptoCurrency.eth)),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(bloc.selectedToken(state), isNull);
      },
    );
  });

  group("address type", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "holds the selection in state and never writes the wallet",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) => bloc.add(const AddressTypeSelected(_otherType)),
      wait: const Duration(milliseconds: 20),
      verify: (bloc) {
        expect((bloc.state as ReceiveLoaded).addressType, _otherType);
        verify(() => walletAddresses.addressFor(_otherType)).called(1);
        verify(
          () => walletAddresses.paymentUriFor(_otherType, any(), token: any(named: "token")),
        ).called(1);
        verifyNever(() => walletAddresses.address = any());
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "switching to a Lightning type receives in BTCLN, and back to the wallet currency",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        stubPaymentUri(_lightningUri);
        bloc.add(const AddressTypeSelected(_otherType));
        await Future.delayed(const Duration(milliseconds: 10));
        expect((bloc.state as ReceiveLoaded).cryptoCurrency, CryptoCurrency.btcln);
        stubPaymentUri(_btcUri);
        bloc.add(const AddressTypeSelected(_defaultType));
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (bloc) {
        expect((bloc.state as ReceiveLoaded).cryptoCurrency, CryptoCurrency.btc);
      },
    );

    final presented = <ReceivePresentation>[];

    blocTest<ReceiveBloc, ReceiveState>(
      "a failed switch keeps the old type and is reported once",
      setUp: () {
        wireDefaults();
        presented.clear();
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.presentation.listen(presented.add);
        await Future.delayed(const Duration(milliseconds: 10));
        when(() => walletAddresses.addressListFor(_otherType)).thenThrow(Exception("boom"));
        bloc.add(const AddressTypeSelected(_otherType));
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (bloc) {
        expect((bloc.state as ReceiveLoaded).addressType, _defaultType);
        expect(presented, [isA<ReceiveAddressTypeChangeFailed>()]);
      },
    );
  });

  group("rotation", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "generates an active address of the selected type, isRotatingAddress false after",
      setUp: () {
        wireDefaults(canGenerate: true);
        when(
          () => (wallet as AddressGenerationWallet).generateNewAddress(
            any(),
            setAsActive: any(named: "setAsActive"),
          ),
        ).thenAnswer((_) async => "bc1qnew");
      },
      build: () => buildBloc(initialAddressType: _otherType),
      act: (bloc) => bloc.add(const AddressRotated()),
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.isRotatingAddress, isFalse);
        verify(
          () =>
              (wallet as AddressGenerationWallet).generateNewAddress(_otherType, setAsActive: true),
        ).called(1);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "droppable: back-to-back rotate events run once",
      setUp: () {
        wireDefaults(canGenerate: true);
        final completer = Completer<String>();
        when(
          () => (wallet as AddressGenerationWallet).generateNewAddress(
            any(),
            setAsActive: any(named: "setAsActive"),
          ),
        ).thenAnswer((_) => completer.future);
        Future.delayed(const Duration(milliseconds: 20), () => completer.complete("bc1qnew"));
      },
      build: buildBloc,
      act: (bloc) {
        bloc
          ..add(const AddressRotated())
          ..add(const AddressRotated());
      },
      wait: const Duration(milliseconds: 100),
      verify: (_) {
        verify(
          () => (wallet as AddressGenerationWallet).generateNewAddress(
            any(),
            setAsActive: any(named: "setAsActive"),
          ),
        ).called(1);
      },
    );

    final presented = <ReceivePresentation>[];

    blocTest<ReceiveBloc, ReceiveState>(
      "a failed rotation clears isRotatingAddress and is reported once",
      setUp: () {
        wireDefaults(canGenerate: true);
        presented.clear();
        when(
          () => (wallet as AddressGenerationWallet).generateNewAddress(
            any(),
            setAsActive: any(named: "setAsActive"),
          ),
        ).thenThrow(Exception("no new address"));
      },
      build: buildBloc,
      act: (bloc) {
        bloc.presentation.listen(presented.add);
        bloc.add(const AddressRotated());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.isRotatingAddress, isFalse);
        expect(presented, [isA<ReceiveAddressRotationFailed>()]);
      },
    );
  });

  group("label", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "sets the label on the current entry through the wallet",
      setUp: () {
        wireDefaults(
          canGenerate: true,
          addressGroups: const [
            AddressGroup(entries: [_btcAddress]),
          ],
        );
        when(
          () => (wallet as AddressGenerationWallet).setAddressLabel(any(), any()),
        ).thenAnswer((_) async {});
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const LabelSubmitted(_btcAddress, "Donations")),
      wait: const Duration(milliseconds: 20),
      verify: (_) {
        verify(
          () => (wallet as AddressGenerationWallet).setAddressLabel(
            any(that: isA<AddressEntry>().having((e) => e.address, "address", "bc1qtestaddress")),
            "Donations",
          ),
        ).called(1);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "the label goes on the address the sheet was opened for, even after the page moved on",
      setUp: () {
        wireDefaults(canGenerate: true);
        when(
          () => (wallet as AddressGenerationWallet).setAddressLabel(any(), any()),
        ).thenAnswer((_) async {});
      },
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        final shownWhenOpened = (bloc.state as ReceiveLoaded).addressEntry;
        when(() => walletAddresses.addressFor(any())).thenReturn("bc1qmovedon");
        addressController.add(null);
        await Future.delayed(const Duration(milliseconds: 10));
        bloc.add(LabelSubmitted(shownWhenOpened, "Rent"));
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (_) {
        verify(
          () => (wallet as AddressGenerationWallet).setAddressLabel(
            any(that: isA<AddressEntry>().having((e) => e.address, "address", "bc1qtestaddress")),
            "Rent",
          ),
        ).called(1);
      },
    );

    final presented = <ReceivePresentation>[];

    blocTest<ReceiveBloc, ReceiveState>(
      "a wallet without labels reports the failure once",
      setUp: () {
        wireDefaults();
        presented.clear();
      },
      build: buildBloc,
      act: (bloc) {
        bloc.presentation.listen(presented.add);
        bloc.add(const LabelSubmitted(_btcAddress, "Donations"));
      },
      wait: const Duration(milliseconds: 20),
      verify: (_) {
        expect(presented, [isA<ReceiveLabelUpdateFailed>()]);
      },
    );
  });

  group("infobox", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "marks the infobox dismissed once",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) => bloc.add(const InfoboxDismissed()),
      wait: const Duration(milliseconds: 20),
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.isInfoboxDismissed, isTrue);
        verify(() => walletInfo.receiveInfoboxDismissed = true).called(1);
        verify(walletInfo.save).called(1);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "no-op when already dismissed",
      setUp: () => wireDefaults(isInfoboxDismissed: true),
      build: buildBloc,
      act: (bloc) => bloc.add(const InfoboxDismissed()),
      wait: const Duration(milliseconds: 20),
      verify: (_) {
        verifyNever(walletInfo.save);
      },
    );
  });

  group("the shown address moved on while the page is open", () {
    final changes = <String, void Function(ReceiveBloc)>{
      "an amount is set": (bloc) =>
          bloc.add(AmountChanged(Money.parse("0.001", CryptoCurrency.btc))),
      "the token changes": (bloc) => bloc.add(const TokenSelected(null)),
      "the payjoin endpoint changes": (_) => payjoinController.add(null),
      "the wallet moves its address on": (_) => addressController.add(null),
    };

    for (final change in changes.entries) {
      blocTest<ReceiveBloc, ReceiveState>(
        "the text and the QR show the same address when ${change.key}",
        setUp: () {
          wireDefaults(currentAddress: "bc1qpaid");
          when(
            () => walletAddresses.paymentUriFor(any(), any(), token: any(named: "token")),
          ).thenAnswer(
            (invocation) => BitcoinURI(
              address: walletAddresses.addressFor(_defaultType),
              amount: invocation.positionalArguments[1] as String,
            ),
          );
          when(() => fiatRateService.convert(any(), any())).thenReturn(null);
        },
        build: buildBloc,
        act: (bloc) async {
          await Future.delayed(const Duration(milliseconds: 10));
          when(() => walletAddresses.addressFor(any())).thenReturn("bc1qnext");
          change.value(bloc);
          await Future.delayed(const Duration(milliseconds: 20));
        },
        verify: (bloc) {
          final state = bloc.state as ReceiveLoaded;
          expect(state.addressEntry.address, "bc1qnext");
          expect(state.paymentUri.address, "bc1qnext");
        },
      );
    }

    blocTest<ReceiveBloc, ReceiveState>(
      "a new address the wallet moved to gets its own payjoin session",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        clearInteractions(addressService);
        addressController.add(null);
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (_) {
        verify(() => addressService.ensurePayjoinSession(wallet, _defaultType)).called(1);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "the address it moved to becomes the wallet's current one",
      setUp: () => wireDefaults(
        canGenerate: true,
        addressGroups: const [AddressGroup(entries: [_btcAddress])],
      ),
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        when(() => walletAddresses.addressFor(any())).thenReturn("bc1qnext");
        addressController.add(null);
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (_) => verify(() => walletAddresses.address = "bc1qnext").called(1),
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "it follows the address of the type picked after opening",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        bloc.add(const AddressTypeSelected(_otherType));
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (_) {
        verifyInOrder([
          () => addressService.addressChanges(wallet, _defaultType),
          () => addressService.addressChanges(wallet, _otherType),
        ]);
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "on Lightning a moved address keeps the invoice on screen",
      setUp: () {
        wireDefaults(initialUri: _lightningUri);
        stubInvoice();
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(AmountChanged(Money.parse("0.0001", CryptoCurrency.btcln)));
        await Future.delayed(const Duration(milliseconds: 20));
        stubPaymentUri(_lightningUri);
        addressController.add(null);
        await Future.delayed(const Duration(milliseconds: 10));
      },
      verify: (bloc) => expect((bloc.state as ReceiveLoaded).paymentUri, _invoiceUri),
    );
  });

  group("input currency", () {
    test("an amount switches to the new fiat together with its rate", () async {
      wireDefaults();
      final btc = Money.parse("0.001", CryptoCurrency.btc);
      final rate = Completer<void>();
      when(() => fiatRateService.convert(any(), any())).thenAnswer((invocation) {
        final to = invocation.positionalArguments[1];
        return switch (to) {
          FiatCurrency.usd => Money.parse("45.44", FiatCurrency.usd),
          FiatCurrency.jpy => Money.parse("7000", FiatCurrency.jpy),
          _ => null,
        };
      });
      when(
        () => fiatRateService.ensureRateFor(any(), FiatCurrency.jpy),
      ).thenAnswer((_) => rate.future);

      final bloc = buildBloc();
      final states = <ReceiveLoaded>[];
      final sub = bloc.stream.listen((state) {
        if (state is ReceiveLoaded) {
          states.add(state);
        }
      });
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(btc));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const InputCurrencySelected(FiatCurrency.jpy));
      await Future.delayed(const Duration(milliseconds: 10));
      expect((bloc.state as ReceiveLoaded).inputCurrency, CryptoCurrency.btc);
      expect((bloc.state as ReceiveLoaded).isSwitchingCurrency, isTrue);

      rate.complete();
      await Future.delayed(const Duration(milliseconds: 10));
      await sub.cancel();
      await bloc.close();

      final last = states.last;
      expect(last.inputCurrency, FiatCurrency.jpy);
      expect(last.isSwitchingCurrency, isFalse);
      expect(last.amountInInputCurrency, Money.parse("7000", FiatCurrency.jpy));
      expect(last.requestedAmount, btc);
      expect(
        states.where((s) => s.fiatCurrency != null).map((s) => s.fiatEquivalent?.currency),
        everyElement(FiatCurrency.jpy),
      );
    });

    test("without a rate for the new fiat it stays on the old currency and says so", () async {
      wireDefaults();
      final btc = Money.parse("0.001", CryptoCurrency.btc);
      when(() => fiatRateService.convert(any(), any())).thenAnswer(
        (invocation) => invocation.positionalArguments[1] == FiatCurrency.usd
            ? Money.parse("45.44", FiatCurrency.usd)
            : null,
      );

      final bloc = buildBloc();
      final presented = <ReceivePresentation>[];
      final sub = bloc.presentation.listen(presented.add);
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(btc));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const InputCurrencySelected(FiatCurrency.jpy));
      await Future.delayed(const Duration(milliseconds: 10));
      await sub.cancel();
      await bloc.close();

      final state = bloc.state as ReceiveLoaded;
      expect(state.inputCurrency, CryptoCurrency.btc);
      expect(state.isSwitchingCurrency, isFalse);
      expect(state.requestedAmount, btc);
      expect(presented, [isA<ReceiveFiatRateUnavailable>()]);
    });

    test("a switch the user already moved on from doesn't report its missing rate", () async {
      wireDefaults();
      final btc = Money.parse("0.001", CryptoCurrency.btc);
      final jpyRate = Completer<void>();
      when(() => fiatRateService.convert(any(), any())).thenAnswer(
        (invocation) => invocation.positionalArguments[1] == FiatCurrency.eur
            ? Money.parse("40", FiatCurrency.eur)
            : null,
      );
      when(
        () => fiatRateService.ensureRateFor(any(), FiatCurrency.jpy),
      ).thenAnswer((_) => jpyRate.future);

      final bloc = buildBloc();
      final presented = <ReceivePresentation>[];
      final sub = bloc.presentation.listen(presented.add);
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(btc));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const InputCurrencySelected(FiatCurrency.jpy));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(FiatCurrency.eur));
      await Future.delayed(const Duration(milliseconds: 10));
      jpyRate.complete();
      await Future.delayed(const Duration(milliseconds: 10));
      await sub.cancel();
      await bloc.close();

      expect((bloc.state as ReceiveLoaded).inputCurrency, FiatCurrency.eur);
      expect(presented, isEmpty);
    });

    test("an amount that comes back unchanged in fiat keeps the crypto it came from", () async {
      wireDefaults();
      final btc = Money.parse("0.002", CryptoCurrency.btc);
      final usd = Money.parse("90.88", FiatCurrency.usd);
      when(() => fiatRateService.convert(any(), any())).thenAnswer(
        (invocation) => invocation.positionalArguments[0] == btc
            ? usd
            : Money.parse("0.00199999", CryptoCurrency.btc),
      );

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(btc));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(FiatCurrency.usd));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(usd));
      await Future.delayed(const Duration(milliseconds: 10));
      await bloc.close();

      final state = bloc.state as ReceiveLoaded;
      expect(state.requestedAmount, btc);
      expect(state.fiatEquivalent, usd);
    });

    test("switching to a fiat and a price tick don't change the requested amount", () async {
      wireDefaults();
      final btc = Money.parse("0.002", CryptoCurrency.btc);
      final eur = Money.parse("150.37", FiatCurrency.eur);
      when(() => fiatRateService.convert(any(), any())).thenAnswer(
        (invocation) => switch (invocation.positionalArguments[1]) {
          FiatCurrency.eur => eur,
          FiatCurrency.usd => Money.parse("180.12", FiatCurrency.usd),
          _ => Money.parse("0.00199999", CryptoCurrency.btc),
        },
      );

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(btc));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(FiatCurrency.eur));
      await Future.delayed(const Duration(milliseconds: 10));
      rateChangesController.add(FiatCurrency.usd);
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(CryptoCurrency.btc));
      await Future.delayed(const Duration(milliseconds: 10));
      await bloc.close();

      final state = bloc.state as ReceiveLoaded;
      expect(state.requestedAmount, btc);
      expect(state.requestedFiat, isNull);
    });

    test("a fiat other than the app's keeps its rate fresh for the display", () async {
      wireDefaults();
      when(
        () => fiatRateService.convert(any(), any()),
      ).thenReturn(Money.parse("150.37", FiatCurrency.eur));

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(Money.parse("0.002", CryptoCurrency.btc)));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(FiatCurrency.eur));
      await Future.delayed(const Duration(milliseconds: 10));
      clearInteractions(fiatRateService);
      rateChangesController.add(FiatCurrency.usd);
      await Future.delayed(const Duration(milliseconds: 10));
      await bloc.close();

      verify(() => fiatRateService.ensureRateFor(CryptoCurrency.btc, FiatCurrency.eur)).called(1);
    });

    test("a price tick without a rate keeps the fiat line of a crypto amount", () async {
      wireDefaults();
      final usd = Money.parse("714.65", FiatCurrency.usd);
      when(() => fiatRateService.convert(any(), any())).thenReturn(usd);

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(Money.parse("0.5", CryptoCurrency.eth)));
      await Future.delayed(const Duration(milliseconds: 10));
      when(() => fiatRateService.convert(any(), any())).thenReturn(null);
      rateChangesController.add(FiatCurrency.usd);
      await Future.delayed(const Duration(milliseconds: 10));
      await bloc.close();

      expect((bloc.state as ReceiveLoaded).fiatEquivalent, usd);
    });

    test("a typed fiat amount keeps following its rate", () async {
      wireDefaults();
      final usd = Money.parse("25", FiatCurrency.usd);
      final before = Money.parse("0.00056284", CryptoCurrency.btc);
      final after = Money.parse("0.00055000", CryptoCurrency.btc);
      when(() => fiatRateService.convert(any(), any())).thenReturn(before);

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(FiatCurrency.usd));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(usd));
      await Future.delayed(const Duration(milliseconds: 10));
      when(() => fiatRateService.convert(any(), any())).thenReturn(after);
      rateChangesController.add(FiatCurrency.usd);
      await Future.delayed(const Duration(milliseconds: 10));
      await bloc.close();

      final state = bloc.state as ReceiveLoaded;
      expect(state.requestedAmount, after);
      expect(state.requestedFiat, usd);
      expect(state.fiatEquivalent, usd);
    });

    test("a price tick without a rate keeps the amount the user asked for", () async {
      wireDefaults();
      final usd = Money.parse("25", FiatCurrency.usd);
      final btc = Money.parse("0.00056284", CryptoCurrency.btc);
      when(() => fiatRateService.convert(any(), any())).thenReturn(btc);

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(FiatCurrency.usd));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(usd));
      await Future.delayed(const Duration(milliseconds: 10));

      when(() => fiatRateService.convert(any(), any())).thenReturn(null);
      rateChangesController.add(FiatCurrency.usd);
      await Future.delayed(const Duration(milliseconds: 10));
      await bloc.close();

      final state = bloc.state as ReceiveLoaded;
      expect(state.requestedAmount, btc);
      expect(state.fiatEquivalent, usd);
    });

    test("a price tick that waited on the rate doesn't bring back an older amount", () async {
      wireDefaults();
      final bigJpy = Money.parse("7000", FiatCurrency.jpy);
      final smallJpy = Money.parse("100", FiatCurrency.jpy);
      final bigBtc = Money.parse("0.001", CryptoCurrency.btc);
      final smallBtc = Money.parse("0.00001", CryptoCurrency.btc);
      when(() => fiatRateService.convert(any(), any())).thenAnswer((invocation) {
        final amount = invocation.positionalArguments[0];
        if (amount == bigJpy) {
          return bigBtc;
        }
        if (amount == smallJpy) {
          return smallBtc;
        }
        return null;
      });

      final bloc = buildBloc();
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(const InputCurrencySelected(FiatCurrency.jpy));
      await Future.delayed(const Duration(milliseconds: 10));
      bloc.add(AmountChanged(bigJpy));
      await Future.delayed(const Duration(milliseconds: 10));

      final rate = Completer<void>();
      when(() => fiatRateService.ensureRateFor(any(), any())).thenAnswer((_) => rate.future);
      bloc.add(AmountChanged(smallJpy));
      await Future.delayed(const Duration(milliseconds: 10));
      rateChangesController.add(FiatCurrency.usd);
      await Future.delayed(const Duration(milliseconds: 10));
      rate.complete();
      await Future.delayed(const Duration(milliseconds: 20));
      await bloc.close();

      final state = bloc.state as ReceiveLoaded;
      expect(state.fiatEquivalent, smallJpy);
      expect(state.requestedAmount, smallBtc);
      final uriAmounts = verify(
        () => walletAddresses.paymentUriFor(any(), captureAny(), token: any(named: "token")),
      ).captured;
      expect(uriAmounts.last, smallBtc.toStringWithPrecision());
    });
  });

  group("addresses page closed", () {
    blocTest<ReceiveBloc, ReceiveState>(
      "refreshes address entry and payment URI for the selected type",
      setUp: wireDefaults,
      build: buildBloc,
      act: (bloc) async {
        await Future.delayed(const Duration(milliseconds: 10));
        when(() => walletAddresses.addressFor(any())).thenReturn("bc1qpicked");
        bloc.add(const AddressesPageClosed());
      },
      wait: const Duration(milliseconds: 20),
      verify: (bloc) {
        expect((bloc.state as ReceiveLoaded).addressEntry.address, "bc1qpicked");
        verify(
          () => walletAddresses.paymentUriFor(_defaultType, any(), token: any(named: "token")),
        ).called(2);
      },
    );
  });

  group("streams", () {
    test("closing the bloc releases the rate, payjoin and address streams", () async {
      wireDefaults();
      final bloc = buildBloc();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(rateChangesController.hasListener, isTrue);
      expect(payjoinController.hasListener, isTrue);
      expect(addressController.hasListener, isTrue);

      await bloc.close();

      expect(rateChangesController.hasListener, isFalse);
      expect(payjoinController.hasListener, isFalse);
      expect(addressController.hasListener, isFalse);
    });

    test("a bloc that never got Init listens to nothing", () async {
      wireDefaults();
      final bloc = ReceiveBloc(
        wallet: wallet,
        addressService: addressService,
        fiatRateService: fiatRateService,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(rateChangesController.hasListener, isFalse);
      expect(payjoinController.hasListener, isFalse);
      await bloc.close();
    });

    blocTest<ReceiveBloc, ReceiveState>(
      "fiat rate change refreshes fiatEquivalent when amount is set",
      setUp: () {
        wireDefaults();
        when(
          () => fiatRateService.convert(any(), any()),
        ).thenReturn(Money.parse("50000.00", FiatCurrency.usd));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(AmountChanged(Money.parse("1.0", CryptoCurrency.btc)));
        await Future.delayed(const Duration(milliseconds: 20));
        rateChangesController.add(FiatCurrency.usd);
        await Future.delayed(const Duration(milliseconds: 20));
      },
      verify: (_) {
        verify(() => fiatRateService.convert(any(), any())).called(greaterThan(1));
      },
    );

    blocTest<ReceiveBloc, ReceiveState>(
      "payjoin endpoint stream rebuilds the payment URI",
      setUp: wireDefaults,
      build: buildBloc,
      act: (_) async {
        await Future.delayed(const Duration(milliseconds: 20));
        stubPaymentUri(
          BitcoinURI(address: _btcAddress.address, amount: "", pjUri: "https://payjo.in/abc"),
        );
        payjoinController.add(null);
        await Future.delayed(const Duration(milliseconds: 20));
      },
      verify: (bloc) {
        final state = bloc.state as ReceiveLoaded;
        expect(state.paymentUri.toString(), contains("pj="));
        expect(state.hasPayjoin, isTrue);
      },
    );
  });
}

class _FakeBalance extends Fake implements Balance {}
