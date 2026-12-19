import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_checkout_gateway.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_headless_client_service.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_headless_credentials.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_session_service.dart";
import "package:cake_wallet/new-ui/viewmodels/onramper_headless_checkout/bloc/onramper_headless_checkout_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/onramper_headless_checkout/onramper_headless_checkout_args.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:onramper_flutter/onramper_flutter.dart";
// The SDK only exposes its host-api seam through the generated pigeon file.
// ignore: implementation_imports
import "package:onramper_flutter/src/platform/pigeon.g.dart";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const args = OnramperHeadlessCheckoutArgs(
    fiat: FiatCurrency.usd,
    curr: CryptoCurrency.btc,
    fiatAmount: 100,
    quotedRate: 60000,
    destinationId: "btc",
    network: "bitcoin",
    walletAddress: "bc1qtestaddress",
    paymentMethod: "applepay",
    buttonStyle: CheckoutButtonStyle(),
    rampId: "moonpay",
  );

  late _FakeOnramperHostApi hostApi;
  late OnramperClient client;

  setUp(() {
    S.current = const S();
    hostApi = _FakeOnramperHostApi();
    client = OnramperClient.forTesting(
      configuration: const OnramperConfiguration(apiKey: "pk_test", clientId: "client"),
      hostApi: hostApi,
    );
  });

  tearDown(() => client.dispose());

  OnramperHeadlessCheckoutBloc buildBloc({
    Future<OnramperCheckoutGateway> Function()? checkoutGateway,
  }) => OnramperHeadlessCheckoutBloc(
    clientService: _FakeClientService(
      checkoutGateway ?? () async => SdkOnramperCheckoutGateway(client),
    ),
    args: args,
  );

  Future<OnramperHeadlessCheckoutState> settledState(OnramperHeadlessCheckoutBloc bloc) =>
      bloc.stream.firstWhere((state) => state is! OnramperHeadlessCheckoutNotLoaded);

  test("prepares a checkout intent for the selected quote and exposes the native button", () async {
    final bloc = buildBloc();

    final state = await settledState(bloc);

    expect(state, isA<OnramperHeadlessCheckoutReady>());
    final transactionData = hostApi.lastRequest!.transactionData;
    expect(transactionData.source, "usd");
    expect(transactionData.destination, "btc");
    expect(transactionData.amount, 100);
    expect(transactionData.paymentMethod, "applepay");
    expect(transactionData.wallet.network, "bitcoin");
    expect(transactionData.wallet.address, "bc1qtestaddress");
    expect(hostApi.lastRequest!.onlyOnramps, ["moonpay"]);

    await bloc.close();
    expect(hostApi.cancelledHandles, ["handle-1"]);
  });

  test("fails with a web fallback when the amount is above the provider's limit", () async {
    hostApi.requirements = [
      CheckoutRequirementDto(
        type: CheckoutRequirementTypeDto.amountLimit,
        amountLimit: AmountLimitRequirementDto(
          providerId: "moonpay",
          amountLimitSatisfied: false,
          minAmountLimit: 20,
          maxAmountLimit: 50,
        ),
      ),
    ];
    final bloc = buildBloc();

    final state = await settledState(bloc);

    expect(state, isA<OnramperHeadlessCheckoutFailed>());
    final failure = state as OnramperHeadlessCheckoutFailed;
    expect(failure.message, contains("50"));
    expect(failure.canFallBackToWebCheckout, isTrue);
    expect(hostApi.cancelledHandles, ["handle-1"]);
    await bloc.close();
  });

  test("shows the SDK's user message and support code when the intent is rejected", () async {
    hostApi.requirementsError = PlatformException(
      code: "checkout_forbidden",
      details: OnramperErrorDto(
        kind: OnramperErrorKindDto.checkoutForbidden,
        message: "region blocked",
        userMessage: "Not available in your region.",
        supportCode: "OR-403",
        recoverable: false,
      ),
    );
    final bloc = buildBloc();

    final state = await settledState(bloc) as OnramperHeadlessCheckoutFailed;

    expect(state.message, "Not available in your region.");
    expect(state.supportCode, "OR-403");
    expect(state.canFallBackToWebCheckout, isTrue);
    await bloc.close();
  });

  test("falls back to the web checkout when the session cannot be minted", () async {
    final bloc = buildBloc(
      checkoutGateway: () async => throw OnramperSessionException("helper down"),
    );

    final state = await settledState(bloc) as OnramperHeadlessCheckoutFailed;

    expect(state.canFallBackToWebCheckout, isTrue);
    await bloc.close();
  });

  test("reports completion with the transaction id from the SDK", () async {
    final bloc = buildBloc();
    await settledState(bloc);

    client.onTransactionIdChanged("tx-123");
    client.onEvent(CheckoutEventDto(kind: CheckoutEventKindDto.completed, checkoutId: "c-1"));

    final state = await bloc.stream.firstWhere(
      (state) => state is OnramperHeadlessCheckoutCompleted,
    );
    expect((state as OnramperHeadlessCheckoutCompleted).transactionId, "tx-123");
    await bloc.close();
  });

  test("does not offer the web checkout once a transaction exists", () async {
    final bloc = buildBloc();
    await settledState(bloc);

    client.onTransactionIdChanged("tx-123");
    client.onEvent(
      CheckoutEventDto(
        kind: CheckoutEventKindDto.failed,
        error: OnramperErrorDto(
          kind: OnramperErrorKindDto.providerFailed,
          message: "status unknown",
          userMessage: "Check your transaction status.",
          supportCode: "OR-500",
          recoverable: false,
        ),
      ),
    );

    final state =
        await bloc.stream.firstWhere((state) => state is OnramperHeadlessCheckoutFailed)
            as OnramperHeadlessCheckoutFailed;
    expect(state.canFallBackToWebCheckout, isFalse);
    expect(state.supportCode, "OR-500");
    await bloc.close();
  });
}

const _testCredentials = OnramperHeadlessCredentials(
  apiKey: "pk_test",
  clientId: "client",
);

class _FakeClientService extends OnramperHeadlessClientService {
  _FakeClientService(this._checkoutGateway)
    : super(
        sessionService: OnramperSessionService(credentials: _testCredentials),
        credentials: _testCredentials,
      );

  final Future<OnramperCheckoutGateway> Function() _checkoutGateway;
  @override
  Future<OnramperCheckoutGateway> checkoutGateway() => _checkoutGateway();
}

class _FakeOnramperHostApi implements OnramperHostApi {
  CheckoutIntentRequestDto? lastRequest;
  List<CheckoutRequirementDto> requirements = [];
  Exception? requirementsError;
  final List<String> cancelledHandles = [];

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => "";

  @override
  Future<void> configure(ConfigurationDto config) async {}

  @override
  Future<void> initialize(SessionCredentialsDto credentials) async {}

  @override
  Future<CheckoutRequirementsResultDto> getCheckoutRequirements(
    CheckoutIntentRequestDto request,
    UserPrefillDto? prefill,
    CheckoutButtonStyleDto? buttonStyle,
  ) async {
    lastRequest = request;
    final error = requirementsError;
    if (error != null) {
      throw error;
    }
    return CheckoutRequirementsResultDto(
      headlessCheckoutId: "checkout-1",
      requirements: requirements,
      quote: QuoteDto(
        quoteId: "q-1",
        ramp: "moonpay",
        rate: 60000,
        networkFee: 1,
        transactionFee: 2,
        payout: 0.0016,
        paymentMethod: "applepay",
      ),
      buttonHandle: "handle-1",
    );
  }

  @override
  Future<void> reset() async {}

  @override
  Future<void> signOut() async {}

  @override
  Future<void> cancelPreparedIntent(String buttonHandle) async =>
      cancelledHandles.add(buttonHandle);

  @override
  Future<void> dispose() async {}

  @override
  Future<void> provideRefreshedSession(SessionCredentialsDto credentials) async {}

  @override
  Future<void> failRefreshedSession(String reason) async {}

  @override
  Future<String> sdkVersion() async => "0.0.0-fake";
}
