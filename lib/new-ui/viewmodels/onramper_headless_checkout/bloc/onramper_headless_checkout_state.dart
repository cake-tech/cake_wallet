part of "onramper_headless_checkout_bloc.dart";

@immutable
sealed class OnramperHeadlessCheckoutState {
  const OnramperHeadlessCheckoutState();
}

final class OnramperHeadlessCheckoutNotLoaded extends OnramperHeadlessCheckoutState {
  const OnramperHeadlessCheckoutNotLoaded();
}

final class OnramperHeadlessCheckoutReady extends OnramperHeadlessCheckoutState {
  const OnramperHeadlessCheckoutReady(this.requirements);

  final CheckoutRequirementsResult requirements;
}

sealed class OnramperHeadlessCheckoutSubmitted extends OnramperHeadlessCheckoutState {
  const OnramperHeadlessCheckoutSubmitted(this.transactionId);

  final String? transactionId;
}

final class OnramperHeadlessCheckoutPaymentPending extends OnramperHeadlessCheckoutSubmitted {
  const OnramperHeadlessCheckoutPaymentPending(super.transactionId);
}

final class OnramperHeadlessCheckoutCompleted extends OnramperHeadlessCheckoutSubmitted {
  const OnramperHeadlessCheckoutCompleted(super.transactionId);
}

final class OnramperHeadlessCheckoutFailed extends OnramperHeadlessCheckoutState {
  const OnramperHeadlessCheckoutFailed({
    required this.message,
    required this.canFallBackToWebCheckout,
    this.supportCode,
  });

  final String message;
  final String? supportCode;

  final bool canFallBackToWebCheckout;
}
