import "dart:async";
import "dart:ui";

import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/utils/device_info.dart';
import 'package:cake_wallet/utils/show_bar.dart';
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter/foundation.dart";
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensitive_clipboard/sensitive_clipboard.dart';

class ClipboardUtil {
  static const _nativeUtils = MethodChannel("com.cake_wallet/native_utils");
  static const _desktopLifetime = Duration(seconds: 60);

  static String? _sensitiveText;
  static Timer? _clearTimer;
  static AppLifecycleListener? _lifecycleListener;

  static Future<void> setSensitiveDataToClipboard(ClipboardData data,
      {bool isSensitive = true}) async {
    if (!isSensitive) {
      return Clipboard.setData(data);
    }

    if (DeviceInfo.instance.isMobile) {
      await SensitiveClipboard.copy(data.text);
      return;
    }

    return _copyTemporarily(data);
  }

  /// Copies [text] to the clipboard and shows [message], or "Copied to
  /// Clipboard", in a confirmation toast. Prefer this for any user-facing copy
  /// action so the feedback stays consistent across the app.
  static Future<void> copyToClipboard(
    BuildContext context,
    String text, {
    String? message,
    bool isSensitive = false,
  }) async {
    await setSensitiveDataToClipboard(ClipboardData(text: text), isSensitive: isSensitive);
    if (!context.mounted) {
      return;
    }

    final copied = message ?? S.of(context).copied_to_clipboard;
    if (!isSensitive || DeviceInfo.instance.isMobile) {
      unawaited(showBar<void>(context, copied));
      return;
    }

    final expiry = S.of(context).clipboard_clears_in_seconds("${_desktopLifetime.inSeconds}");
    unawaited(
      showBar<void>(
        context,
        "$copied\n$expiry",
        duration: const Duration(seconds: 3),
        isDismissible: false,
      ),
    );
  }

  static Future<void> clearSensitiveData() async {
    final text = _sensitiveText;
    if (text == null) {
      return;
    }

    _clearTimer?.cancel();
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      _sensitiveText = null;
      return _nativeUtils.invokeMethod<void>("clearConcealed");
    }

    try {
      final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
      if (_sensitiveText == text && clipboard?.text == text) {
        await Clipboard.setData(const ClipboardData(text: ""));
      }

      // GNOME on Wayland ignores clipboard changes from an app that isn't focused,
      // so on Linux the text is kept to try again on focus.
      final mayBeIgnored =
          defaultTargetPlatform == TargetPlatform.linux &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
      if (!mayBeIgnored && _sensitiveText == text) {
        _sensitiveText = null;
      }
    } on PlatformException catch (e) {
      printV("Failed to clear the clipboard: ${e.message}");
      if (_sensitiveText == text) {
        _clearTimer?.cancel();
        _clearTimer = Timer(const Duration(seconds: 5), clearSensitiveData);
      }
    }
  }

  static Future<void> _copyTemporarily(ClipboardData data) {
    _sensitiveText = data.text;
    _clearTimer?.cancel();
    _clearTimer = Timer(_desktopLifetime, clearSensitiveData);
    _lifecycleListener ??= AppLifecycleListener(
      onHide: _clearOnHide,
      onResume: _clearAgainOnResume,
      onExitRequested: _clearOnExit,
    );

    if (defaultTargetPlatform == TargetPlatform.macOS) {
      return _nativeUtils.invokeMethod<void>("copyConcealed", data.text);
    }
    return Clipboard.setData(data);
  }

  static Future<void> _clearOnHide() async {
    final isOnlyCoveredByAnotherWindow =
        defaultTargetPlatform == TargetPlatform.macOS &&
        await _nativeUtils.invokeMethod<bool>("isMinimizedOrHidden") == false;
    if (!isOnlyCoveredByAnotherWindow) {
      await clearSensitiveData();
    }
  }

  static void _clearAgainOnResume() {
    if (_clearTimer?.isActive == false) {
      clearSensitiveData();
    }
  }

  static Future<AppExitResponse> _clearOnExit() async {
    await clearSensitiveData().timeout(const Duration(seconds: 1), onTimeout: () {});
    return AppExitResponse.exit;
  }
}
