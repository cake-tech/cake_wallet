import "dart:async";

import "package:bloc/bloc.dart";
import "package:bloc_concurrency/bloc_concurrency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_checkout_gateway.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_headless_client_service.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/simulated_onramper_checkout_gateway.dart";
import "package:cake_wallet/new-ui/viewmodels/onramper_headless_checkout/onramper_headless_checkout_args.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:meta/meta.dart";
import "package:onramper_flutter/onramper_flutter.dart";

part "onramper_headless_checkout_event.dart";

part "onramper_headless_checkout_state.dart";

class OnramperHeadlessCheckoutBloc
    extends Bloc<OnramperHeadlessCheckoutEvent, OnramperHeadlessCheckoutState> {
  OnramperHeadlessCheckoutBloc({
    required OnramperHeadlessClientService clientService,
    required this.args,
  }) : _clientService = clientService,
       super(const OnramperHeadlessCheckoutNotLoaded()) {
    on<_Init>(_init, transformer: droppable());
    on<CheckoutEventReceived>(_onCheckoutEventReceived, transformer: sequential());
    on<CheckoutRetryRequested>(_onCheckoutRetryRequested, transformer: droppable());
    on<SimulatedCheckoutRequested>(_onSimulatedCheckoutRequested, transformer: droppable());

    add(const _Init());
  }

  final OnramperHeadlessClientService _clientService;
  final OnramperHeadlessCheckoutArgs args;

  OnramperCheckoutGateway? _gateway;
  StreamSubscription<CheckoutEvent>? _checkoutEventSubscription;
  int _preparationCount = 0;

  bool get isSimulatedCheckout => _clientService.isSimulated;

  Future<void> _init(_Init event, Emitter<OnramperHeadlessCheckoutState> emit) =>
      _prepareCheckout(emit);

  Future<void> _onCheckoutRetryRequested(
    CheckoutRetryRequested event,
    Emitter<OnramperHeadlessCheckoutState> emit,
  ) => _prepareCheckout(emit);

  Future<void> _onSimulatedCheckoutRequested(
    SimulatedCheckoutRequested event,
    Emitter<OnramperHeadlessCheckoutState> emit,
  ) async {
    final gateway = _gateway;

    if (gateway is! SimulatedOnramperCheckoutGateway) {
      throw StateError("Simulated checkout requested while the real SDK is in use");
    }

    await gateway.runCheckout(event.outcome);
  }

  Future<void> _onCheckoutEventReceived(
    CheckoutEventReceived event,
    Emitter<OnramperHeadlessCheckoutState> emit,
  ) async {
    final transactionId = _gateway?.currentTransactionId;

    switch (event.checkoutEvent.kind) {
      case CheckoutEventKind.completed:
        emit(OnramperHeadlessCheckoutCompleted(transactionId));
      case CheckoutEventKind.paymentPending:
        emit(OnramperHeadlessCheckoutPaymentPending(transactionId));
      case CheckoutEventKind.failed:
        final error = event.checkoutEvent.error;

        printV("Onramper checkout failed: ${error?.kind} ${error?.message} ${error?.debugInfo}");

        emit(
          OnramperHeadlessCheckoutFailed(
            message: error?.userMessage ?? OnramperError.genericUserMessage,
            supportCode: error?.supportCode,
            canFallBackToWebCheckout: transactionId == null,
          ),
        );
      default:
        break;
    }
  }

  Future<void> _prepareCheckout(Emitter<OnramperHeadlessCheckoutState> emit) async {
    final preparation = ++_preparationCount;
    emit(const OnramperHeadlessCheckoutNotLoaded());

    try {
      final gateway = await _clientService.checkoutGateway();
      _gateway = gateway;
      _checkoutEventSubscription ??= gateway.events.listen(
        (checkoutEvent) => add(CheckoutEventReceived(checkoutEvent)),
      );

      final requirements = await gateway.prepareCheckout(args);

      final unmetAmountLimit = requirements.requirements
          .map((requirement) => requirement.amountLimit)
          .whereType<AmountLimitRequirement>()
          .where((limit) => !limit.amountLimitSatisfied)
          .firstOrNull;

      if (unmetAmountLimit != null) {
        await gateway.cancelPreparedCheckout(requirements.buttonHandle);

        emit(
          _amountOutOfRangeFailure(
            min: unmetAmountLimit.minAmountLimit,
            max: unmetAmountLimit.maxAmountLimit,
          ),
        );

        return;
      }

      emit(OnramperHeadlessCheckoutReady(requirements));
    } on OnramperError catch (e) {
      if (e.kind == OnramperErrorKind.intentInvalidated && preparation != _preparationCount) {
        return;
      }

      printV("Onramper checkout preparation failed: ${e.kind} ${e.message} ${e.debugInfo}");

      if (e.kind == OnramperErrorKind.amountOutOfRange) {
        emit(_amountOutOfRangeFailure(min: e.minAmount, max: e.maxAmount));

        return;
      }

      emit(
        OnramperHeadlessCheckoutFailed(
          message: e.userMessage,
          supportCode: e.supportCode,
          canFallBackToWebCheckout: true,
        ),
      );
    } on Exception catch (e) {
      printV("Onramper checkout preparation failed: $e");

      emit(
        OnramperHeadlessCheckoutFailed(
          message: S.current.please_try_again_later,
          canFallBackToWebCheckout: true,
        ),
      );
    }
  }

  OnramperHeadlessCheckoutFailed _amountOutOfRangeFailure({double? min, double? max}) =>
      OnramperHeadlessCheckoutFailed(
        message: S.current.onramper_checkout_amount_limit(
          "${min ?? 0}",
          max == null ? "-" : "$max",
          args.fiat.name,
        ),
        canFallBackToWebCheckout: true,
      );

  @override
  Future<void> close() async {
    await _checkoutEventSubscription?.cancel();

    final currentState = state;
    if (currentState is OnramperHeadlessCheckoutReady) {
      try {
        await _gateway?.cancelPreparedCheckout(currentState.requirements.buttonHandle);
      } on OnramperError catch (e) {
        printV("Onramper: failed to cancel prepared intent: ${e.message}");
      }
    }

    return super.close();
  }
}
