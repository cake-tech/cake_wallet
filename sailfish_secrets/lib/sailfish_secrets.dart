import "package:flutter/services.dart";

/// Key/value store on the Sailfish Secrets encrypted collection `com0cakewallet0app`.
class SailfishSecrets {
  static const MethodChannel _channel = MethodChannel("cake_wallet/sailfish_secrets");

  Future<String?> read(String key) =>
      _channel.invokeMethod<String>("read", <String, Object>{"key": key});

  Future<void> write(String key, String value) => _channel.invokeMethod<void>(
        "write",
        <String, Object>{"key": key, "value": value},
      );

  Future<void> delete(String key) =>
      _channel.invokeMethod<void>("delete", <String, Object>{"key": key});

  Future<void> deleteAll() => _channel.invokeMethod<void>("deleteAll");

  Future<Map<String, String>> readAll() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>("readAll");
    if (raw == null) {
      return {};
    }
    return raw.map((key, value) => MapEntry("$key", "$value"));
  }
}
