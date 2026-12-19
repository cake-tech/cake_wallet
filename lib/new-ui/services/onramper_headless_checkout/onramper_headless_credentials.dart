import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:onramper_flutter/onramper_flutter.dart";

class OnramperHeadlessCredentials {
  const OnramperHeadlessCredentials({
    required this.apiKey,
    required this.clientId,
    this.environment = OnramperEnvironment.production,
  });

  factory OnramperHeadlessCredentials.forCurrentBuild() => const OnramperHeadlessCredentials(
    apiKey: secrets.onramperApiKey,
    clientId: secrets.onramperIdClientId,
  );

  final String apiKey;
  final String clientId;
  final OnramperEnvironment environment;

  bool get isConfigured => apiKey.isNotEmpty && clientId.isNotEmpty;
}
