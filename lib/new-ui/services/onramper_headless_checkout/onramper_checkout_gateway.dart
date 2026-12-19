import "package:cake_wallet/new-ui/viewmodels/onramper_headless_checkout/onramper_headless_checkout_args.dart";
import "package:onramper_flutter/onramper_flutter.dart";

abstract class OnramperCheckoutGateway {
  Stream<CheckoutEvent> get events;

  String? get currentTransactionId;

  Future<CheckoutRequirementsResult> prepareCheckout(OnramperHeadlessCheckoutArgs args);

  Future<void> cancelPreparedCheckout(String buttonHandle);
}

class SdkOnramperCheckoutGateway implements OnramperCheckoutGateway {
  SdkOnramperCheckoutGateway(this._client);

  final OnramperClient _client;

  @override
  Stream<CheckoutEvent> get events => _client.events;

  @override
  String? get currentTransactionId => _client.currentTransactionId;

  @override
  Future<CheckoutRequirementsResult> prepareCheckout(OnramperHeadlessCheckoutArgs args) async {
    if (_client.state.kind != OnramperStateKind.ready) {
      await _client.reset();
    }

    return _client.getCheckoutRequirements(
      args.toCheckoutIntentRequest(),
      buttonStyle: args.buttonStyle,
    );
  }

  @override
  Future<void> cancelPreparedCheckout(String buttonHandle) =>
      _client.cancelPreparedIntent(buttonHandle);
}
