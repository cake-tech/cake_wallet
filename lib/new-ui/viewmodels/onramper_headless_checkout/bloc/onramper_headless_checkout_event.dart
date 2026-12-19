part of "onramper_headless_checkout_bloc.dart";

@immutable
sealed class OnramperHeadlessCheckoutEvent {
  const OnramperHeadlessCheckoutEvent();
}

final class _Init extends OnramperHeadlessCheckoutEvent {
  const _Init();
}

final class CheckoutEventReceived extends OnramperHeadlessCheckoutEvent {
  const CheckoutEventReceived(this.checkoutEvent);

  final CheckoutEvent checkoutEvent;
}

final class CheckoutRetryRequested extends OnramperHeadlessCheckoutEvent {
  const CheckoutRetryRequested();
}
