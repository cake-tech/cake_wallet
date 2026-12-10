import "dart:io";

import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_checkout_gateway.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_headless_credentials.dart";
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_session_service.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:onramper_flutter/onramper_flutter.dart";

class OnramperHeadlessClientService {
  OnramperHeadlessClientService({
    required OnramperSessionService sessionService,
    required OnramperHeadlessCredentials credentials,
  }) : _sessionService = sessionService,
       _credentials = credentials;

  final OnramperSessionService _sessionService;
  final OnramperHeadlessCredentials _credentials;

  Future<OnramperCheckoutGateway>? _initialization;

  bool get isSupported => Platform.isIOS && _credentials.isConfigured;

  Future<OnramperCheckoutGateway> checkoutGateway() => _initialization ??= _createSdkGateway();

  Future<OnramperCheckoutGateway> _createSdkGateway() async {
    final client = OnramperClient(
      configuration: OnramperConfiguration(
        apiKey: _credentials.apiKey,
        clientId: _credentials.clientId,
        environment: _credentials.environment,
        logLevel: OnramperLogLevel.error,
        logHandler: (record) => printV("Onramper SDK [${record.event}]: ${record.message}"),
      ),
      sessionExpirationHandler: _sessionService.mintSession,
    );

    try {
      final session = await _sessionService.mintSession();

      await client.initialize(sessionId: session.sessionId, sessionToken: session.sessionToken);

      return SdkOnramperCheckoutGateway(client);
    } catch (_) {
      _initialization = null;

      await _disposeQuietly(client);

      rethrow;
    }
  }

  Future<void> _disposeQuietly(OnramperClient client) async {
    try {
      await client.dispose();
    } on OnramperError catch (e) {
      printV("Onramper SDK: failed to dispose client: ${e.message}");
    }
  }
}
