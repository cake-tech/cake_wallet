import "package:flutter/services.dart";

const _utils = MethodChannel("com.cake_wallet/native_utils");

Future<String?> getAppIconNative() => _utils.invokeMethod<String>("get_app_icon");

Future<bool> setAppIconNative(String? name) async {
  try {
    await _utils.invokeMethod<void>("set_app_icon", {"name": name});
    return true;
  } catch (_) {
    return false;
  }
}
