import "dart:convert";

import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_headless_credentials.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:onramper_flutter/onramper_flutter.dart";

class OnramperSessionException implements Exception {
  OnramperSessionException(this.message);

  final String message;

  @override
  String toString() => "OnramperSessionException: $message";
}

class OnramperSessionService {
  OnramperSessionService({required OnramperHeadlessCredentials credentials})
    : _credentials = credentials;

  static const _exchangeHelperHost = "exchange-helper.cakewallet.com";
  static const _sessionPath = "/api/onramper/headless/session";

  final OnramperHeadlessCredentials _credentials;

  Future<SessionCredentials> mintSession() async {
    final response = await ProxyWrapper().post(
      clearnetUri: Uri.https(_exchangeHelperHost, _sessionPath),
      headers: {"Content-Type": "application/json", "x-api-key": secrets.exchangeHelperApiKey},
      body: json.encode({}),
    );

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw OnramperSessionException(
        "Failed to mint session. Status: ${response.statusCode} ${response.body}",
      );
    }

    final body = json.decode(response.body) as Map<String, dynamic>;
    return SessionCredentials(
      sessionId: body["sessionId"] as String,
      sessionToken: body["sessionToken"] as String,
    );
  }
}
