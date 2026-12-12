import 'dart:io';

import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/error_flash_overlay.dart';
import 'package:cake_wallet/entities/preferences_key.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/main.dart';
import 'package:cake_wallet/core/secure_storage.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/support_chat/chatwoot_api.dart';
import 'package:cake_wallet/new-ui/widgets/error_report/error_report_page.dart';
import 'package:cake_wallet/new-ui/widgets/error_report/error_report_popup.dart';
import 'package:cake_wallet/src/widgets/alert_with_one_action.dart';
import 'package:cake_wallet/src/widgets/alert_with_two_actions.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/utils/package_info.dart';
import 'package:cake_wallet/utils/share_util.dart';
import 'package:cake_wallet/utils/show_bar.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cw_core/root_dir.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mailer/flutter_mailer.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import "package:path/path.dart" as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ExceptionHandler {
  static bool _hasError = false;
  static const _coolDownDurationInDays =
      bool.fromEnvironment('hasDevOptions', defaultValue: kDebugMode || kProfileMode) ? 0 : 7;
  static const _supportEmail = "support@cakewallet.com";
  static const _reportSubject = "Mobile App Issue";
  static File? _file;

  static Future<void> _saveException(String? error, StackTrace? stackTrace,
      {String? library}) async {
    await _errorFile();

    String? walletType;
    CustomTrace? programInfo;

    try {
      walletType = getIt.get<AppStore>().wallet?.type.name;

      programInfo = CustomTrace(stackTrace ?? StackTrace.current);
    } catch (_) {}

    final exception = {
      "${DateTime.now()}": {
        "Error": "$error\n\n",
        "WalletType": "$walletType\n\n",
        "VerboseLog":
            "${programInfo?.fileName}#${programInfo?.lineNumber}:${programInfo?.columnNumber} ${programInfo?.callerFunctionName}\n\n",
        "Library": "$library\n\n",
        "StackTrace": stackTrace.toString(),
      }
    };

    const String separator = '''\n\n==========================================================
      ==========================================================\n\n''';

    /// don't save existing errors
    if (_file!.existsSync()) {
      final String fileContent = await _file!.readAsString();
      if (fileContent.contains("${exception.values.first}")) {
        return;
      }
    }

    _file!.writeAsStringSync(
      "$exception $separator",
      mode: FileMode.append,
    );
  }

  static Future<File> _errorFile() async => _file ??= File('${(await getAppDir()).path}/error.txt');

  static String _messageOf(Object exception) {
    try {
      final message = (exception as dynamic).message;
      if (message is String && message.isNotEmpty) return message;
    } catch (_) {}
    return S.current.an_error_occurred;
  }

  static Future<void> _showReportSheet(String message) async {
    final context = navigatorKey.currentContext;
    if (context == null) return;

    final files = [
      await _prepareReport(),
      ...printV.logFiles..sort((a, b) => a.path.compareTo(b.path)),
    ];

    final method = await showCupertinoModalBottomSheet<ErrorReportMethod>(
      context: context,
      backgroundColor: Colors.transparent,
      expand: true,
      builder: (_) => ErrorReportPage(
        message: message,
        files: files,
        onSend: (method) => sendLogs(files, method, isErrorReport: true),
      ),
    );

    if (method == ErrorReportMethod.support && context.mounted) {
      await openSupportChat(context);
    }
  }

  static Future<void> openSupportChat(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).pushNamed(Routes.supportLiveChat);

  static Future<bool> sendLogs(List<File> files, ErrorReportMethod method,
      {bool isErrorReport = false}) async {
    final sent = switch (method) {
      ErrorReportMethod.support => await _sendReportToSupport(files),
      ErrorReportMethod.email => await _sendReportByEmail(files),
      ErrorReportMethod.save => await _saveReport(files),
    };
    if (sent && isErrorReport) {
      await _clearErrorFile();
    }
    return sent || method != ErrorReportMethod.support;
  }

  static Future<File> _prepareReport() async {
    final source = await _errorFile();
    final report = File('${(await getTemporaryDirectory()).path}/error.txt');
    await report.writeAsString(source.existsSync() ? await source.readAsString() : "");
    await _addDeviceInfo(report);
    return report;
  }

  static Future<void> _clearErrorFile() async =>
      (await _errorFile()).writeAsString("", mode: FileMode.write);

  static Future<bool> _sendReportByEmail(List<File> files) async {
    try {
      // Check if a mail client is available
      final bool canSend = await FlutterMailer.canSendMail();

      if (Platform.isIOS && !canSend) {
        printV("Mail app is not available, falling back to the share sheet");
        return await _shareReportToSupport(files);
      }

      final result = await FlutterMailer.send(MailOptions(
        subject: _reportSubject,
        recipients: [_supportEmail],
        attachments: files.map((file) => file.path).toList(),
      ));

      // Sent or saved as a draft. On android we can't know if it was sent or saved
      return result.name == MailerResponse.sent.name ||
          result.name == MailerResponse.saved.name ||
          result.name == MailerResponse.android.name;
    } catch (e, s) {
      _saveException(e.toString(), s);
      return false;
    }
  }

  static Future<bool> _sendReportToSupport(List<File> files) async {
    try {
      // chatwoot doesn't accept plain text attachments, so even a single log goes zipped
      final api = ChatwootApi(getIt.get<SecureStorage>());
      if (files.length == 1 && files.single.path.endsWith(".zip")) {
        await api.sendAttachment(files.single, fileName: p.basename(files.single.path));
      } else {
        await api.sendAttachment(
          await CakeLogger.zip(files),
          fileName: files.length == 1
              ? "${p.basename(files.single.path)}.zip"
              : "logs.zip",
        );
      }
      return true;
    } catch (e, s) {
      printV("Sending the report to support failed: $e\n$s");
    }

    final context = navigatorKey.currentContext;
    if (context != null) {
      await showPopUp<void>(
        context: context,
        builder: (context) => AlertWithOneAction(
          alertTitle: S.of(context).error,
          alertContent: S.of(context).send_report_support_failed,
          buttonText: S.of(context).ok,
          buttonAction: () => Navigator.of(context).pop(),
        ),
      );
    }
    return false;
  }

  static Future<(File, String)> _attachment(List<File> files) async => files.length == 1
      ? (files.single, p.basename(files.single.path))
      : (await CakeLogger.zip(files), "logs.zip");

  static Future<bool> _saveReport(List<File> files) async {
    final (file, fileName) = await _attachment(files);
    return ShareUtil.saveFile(filePath: file.path, fileName: fileName);
  }

  static Future<bool> _shareReportToSupport(List<File> files) async {
    final context = navigatorKey.currentContext;
    if (context == null) {
      return false;
    }

    final zip = await CakeLogger.zip(files);
    final result = await ShareUtil.shareFile(
      filePath: zip.path,
      fileName: "logs.zip",
      context: context,
      subject: _reportSubject,
      text: _supportEmail,
    );
    return result.status == ShareResultStatus.success;
  }

  static Future<void> resetLastPopupDate() async {
    final sharedPrefs = await SharedPreferences.getInstance();
    await sharedPrefs.setString(PreferencesKey.lastPopupDate, DateTime(1971).toString());
  }

  static Future<void> onError(FlutterErrorDetails errorDetails) async {
    if (await onLedgerError(errorDetails)) return;

    if (kDebugMode || kProfileMode) {
      if (_ignoreError(errorDetails.exception.toString()) ||
          _ignoreError(errorDetails.stack.toString()) ||
          _flutterErrorIgnore(errorDetails)) {
        printV("(BELOW ERROR IS IGNORED AND WILL NOT TRIGGER POPUP IN PROD)");
      } else {
        ErrorFlashOverlay.flash();
      }
      FlutterError.presentError(errorDetails);
      errorDetails.toString().split("\n").forEach(printV);
      return;
    }

    if (_ignoreError(errorDetails.exception.toString()) ||
        _ignoreError(errorDetails.stack.toString()) ||
        _flutterErrorIgnore(errorDetails)) {
      return;
    }

    _saveException(
      errorDetails.exceptionAsString(),
      errorDetails.stack,
      library: errorDetails.library,
    );

    if (errorDetails.silent) {
      return;
    }

    final sharedPrefs = await SharedPreferences.getInstance();

    final lastPopupDate =
        DateTime.tryParse(sharedPrefs.getString(PreferencesKey.lastPopupDate) ?? '') ??
            DateTime.now().subtract(Duration(days: _coolDownDurationInDays + 1));

    final durationSinceLastReport = DateTime.now().difference(lastPopupDate).inDays;

    if (_hasError || durationSinceLastReport < _coolDownDurationInDays) {
      return;
    }
    _hasError = true;

    await sharedPrefs.setString(PreferencesKey.lastPopupDate, DateTime.now().toString());

    // Instead of using WidgetsBinding.instance.addPostFrameCallback we
    // await Future.delayed(Duration.zero), which does essentially the same (
    // but doesn't wait for actual frame to be rendered), but it allows us to
    // properly await the execution - which is what we want, without awaiting
    // other code may call functions like Navigator.pop(), and close the alert
    // instead of the intended UI.
    // WidgetsBinding.instance.addPostFrameCallback(
    //   (timeStamp) async {
    await Future.delayed(Duration.zero);
    if (navigatorKey.currentContext != null) {
      final message = _messageOf(errorDetails.exception);
      final sendReport = await showPopUp<bool>(
        context: navigatorKey.currentContext!,
        builder: (context) => ErrorReportPopup(message: message),
      );
      if (sendReport == true) {
        await _showReportSheet(message);
      }
    }

    _hasError = false;
  }

  static const List<String> _ledgerErrors = [
    'Wrong Device Status',
    'PlatformException(133, Failed to write: (Unknown Error: 133), null, null)',
    'PlatformException(IllegalArgument, Unknown deviceId:',
    'ServiceNotSupportedException(ConnectionType.ble, Required service not supported. Write characteristic: false, Notify characteristic: false)',
    'Make sure no other program is communicating with the Ledger',
    'Exception: 6e01', // Wrong App
    'Exception: 6d02',
    'Exception: 6511',
    'Exception: 6e00',
    'Exception: 6985',
    'Exception: 5515',
  ];

  static bool isLedgerError(Object exception) =>
      _ledgerErrors.any((element) => exception.toString().contains(element));

  static Future<bool> onLedgerError(FlutterErrorDetails errorDetails) async {
    if (!isLedgerError(errorDetails.exception)) return false;

    String? interpretErrorCode(String errorCode) {
      if (errorCode.contains("6985")) {
        return S.current.ledger_error_tx_rejected_by_user;
      } else if (errorCode.contains("5515")) {
        return S.current.ledger_error_device_locked;
      } else if (["6e01", "6d02", "6511", "6e00"].any((e) => errorCode.contains(e))) {
        return S.current.ledger_error_wrong_app;
      }
      return null;
    }

    printV(errorDetails.exception);

    if (navigatorKey.currentContext != null) {
      await showPopUp<void>(
        context: navigatorKey.currentContext!,
        builder: (context) => AlertWithOneAction(
          alertTitle: "Ledger Error",
          alertContent: interpretErrorCode(errorDetails.exception.toString()) ??
              S.of(context).ledger_connection_error,
          buttonText: S.of(context).close,
          buttonAction: () => Navigator.of(context).pop(),
        ),
      );
    }

    _hasError = false;
    return true;
  }

  /// Ignore User related errors or system errors
  static bool _ignoreError(String error) =>
      _ignoredErrors.any((element) => error.contains(element));

  static const List<String> _ignoredErrors = const [
    "Bad file descriptor",
    "No space left on device",
    "OS Error: Broken pipe",
    "Can't assign requested address",
    "OS Error: Socket is not connected",
    "Operation timed out",
    "No route to host",
    "Software caused connection abort",
    "Connection reset by peer",
    "Connection timed out",
    "Connection reset by peer",
    "Connection closed before full header was received",
    "Connection closed while receiving data",
    "Connection terminated during handshake",
    "OS Error: Connection refused, errno = 61",
    "PERMISSION_NOT_GRANTED",
    "OS Error: Permission denied",
    "Failed host lookup:",
    "CERTIFICATE_VERIFY_FAILED",
    "Handshake error in client",
    "Error while launching http",
    "OS Error: Network is unreachable",
    "ClientException: Write failed, uri=http",
    "Corrupted wallets seeds",
    "bad_alloc",
    "does not correspond",
    "basic_string",
    "input_stream",
    "input stream error",
    "invalid signature",
    "invalid password",
    "NetworkImage._loadAsync",
    "Invalid image data",
    "SSLV3_ALERT_BAD_RECORD_MAC",
    "PlatformException(already_active, File picker is already active",
    // SVG-related errors
    "SvgParser",
    "SVG parsing error",
    "Invalid SVG",
    "SVG format error",
    "SvgPicture",
    "Unable to load asset",
    // Temporary ignored, More context: Flutter secure storage reads the values as null some times
    // probably when the device was locked and then opened on Cake
    // this is solved by a restart of the app
    // just ignoring until we find a solution to this issue or migrate from flutter secure storage
    "core/auth_service.dart:92",
    "core/key_service.dart:14",
    "Wallet is null",
    "Wrong Device Status: 0x5515 (UNKNOWN)",
    "Command handling failed. With error: hostUnreachable",

    // Android IME/Gboard occasionally reports a caret offset past the end of
    // the text on the platform text-input channel while typing. Non-fatal
    // framework<->platform desync; the app keeps working.
    "invalid selection start",
    "FocusScopeNode was used after being disposed",
    "_getDismissibleFlushbar",
    "_QueuedFuture.execute (package:universal_ble/src/queue.dart:65)",
    "Pending Request Canceled | RequestQueue disposed",
    "reown_core/relay_client/websocket/websocket_handler.dart",
    "Image upload failed due to loss of GPU access",
    "transport error",
    "SdkError.sparkError(field0: Operator RPC error: Connection error: status: Unavailable, message: \"dns error\", details: []",
    "the timeout of the request was reached",

    "support for coin removed, your seedphrase:",
    "Exception: Invalid image data",
  ];

  static Future<void> _addDeviceInfo(File file) async {
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version;
    final appName = packageInfo.appName;
    final package = packageInfo.packageName;

    final deviceInfoPlugin = DeviceInfoPlugin();
    Map<String, dynamic> deviceInfo = {};

    if (Platform.isAndroid) {
      deviceInfo = _readAndroidBuildData(await deviceInfoPlugin.androidInfo);
      deviceInfo["Platform"] = "Android";
    } else if (Platform.isIOS) {
      deviceInfo = _readIosDeviceInfo(await deviceInfoPlugin.iosInfo);
      deviceInfo["Platform"] = "iOS";
    } else if (Platform.isLinux) {
      deviceInfo = _readLinuxDeviceInfo(await deviceInfoPlugin.linuxInfo);
      deviceInfo["Platform"] = "Linux";
    } else if (Platform.isMacOS) {
      deviceInfo = _readMacOsDeviceInfo(await deviceInfoPlugin.macOsInfo);
      deviceInfo["Platform"] = "MacOS";
    } else if (Platform.isWindows) {
      deviceInfo = _readWindowsDeviceInfo(await deviceInfoPlugin.windowsInfo);
      deviceInfo["Platform"] = "Windows";
    }

    await file.writeAsString(
      "App Version: $currentVersion\nApp Name: $appName\nPackage: $package\n\nDevice Info $deviceInfo\n\n",
      mode: FileMode.append,
    );
  }

  static Map<String, dynamic> _readAndroidBuildData(AndroidDeviceInfo build) {
    return <String, dynamic>{
      'brand': build.brand,
      'device': build.device,
      'manufacturer': build.manufacturer,
      'model': build.model,
      'product': build.product,
    };
  }

  static Map<String, dynamic> _readIosDeviceInfo(IosDeviceInfo data) {
    return <String, dynamic>{
      'systemName': data.systemName,
      'systemVersion': data.systemVersion,
      'model': data.model,
      'localizedModel': data.localizedModel,
      'isPhysicalDevice': data.isPhysicalDevice,
    };
  }

  static Map<String, dynamic> _readLinuxDeviceInfo(LinuxDeviceInfo data) {
    return <String, dynamic>{
      'name': data.name,
      'version': data.version,
      'versionCodename': data.versionCodename,
      'versionId': data.versionId,
      'prettyName': data.prettyName,
      'buildId': data.buildId,
      'variant': data.variant,
      'variantId': data.variantId,
    };
  }

  static Map<String, dynamic> _readMacOsDeviceInfo(MacOsDeviceInfo data) {
    return <String, dynamic>{
      'arch': data.arch,
      'model': data.model,
      'kernelVersion': data.kernelVersion,
      'osRelease': data.osRelease,
    };
  }

  static Map<String, dynamic> _readWindowsDeviceInfo(WindowsDeviceInfo data) {
    return <String, dynamic>{
      'majorVersion': data.majorVersion,
      'minorVersion': data.minorVersion,
      'buildNumber': data.buildNumber,
      'productType': data.productType,
      'productName': data.productName,
    };
  }

  static Future<void> showError(String error, {int? delayInSeconds}) async {
    if (_hasError) {
      return;
    }
    _hasError = true;
    if (delayInSeconds != null) {
      Future.delayed(Duration(seconds: delayInSeconds), () => _showCopyPopup(error));
      return;
    }

    await Future.delayed(Duration.zero);
    await _showCopyPopup(error);
  }

  static Future<void> _showCopyPopup(String content) async {
    if (navigatorKey.currentContext != null) {
      final shouldCopy = await showPopUp<bool?>(
        context: navigatorKey.currentContext!,
        builder: (context) {
          return AlertWithTwoActions(
            isDividerExist: true,
            alertTitle: S.of(context).error,
            alertContent: content,
            rightButtonText: S.of(context).copy,
            leftButtonText: S.of(context).close,
            actionRightButton: () {
              Navigator.of(context).pop(true);
            },
            actionLeftButton: () {
              Navigator.of(context).pop();
            },
          );
        },
      );

      if (shouldCopy == true) {
        await Clipboard.setData(ClipboardData(text: content));
        await showBar<void>(
          navigatorKey.currentContext!,
          S.of(navigatorKey.currentContext!).copied_to_clipboard,
        );
      }
    }

    _hasError = false;
  }

  static bool _flutterErrorIgnore(FlutterErrorDetails errorDetails) {
    if (errorDetails.exception.toString().contains("Null check operator used on a null value")) {
      // Most probably a flutter context error so just ignore it if there is no
      // stack we can debug with.
      if (errorDetails.stack == null) {
        return true;
      }

      final stack = errorDetails.stack.toString();
      if (stack.contains("handleFocusHighlightModeChange") ||
          stack.contains("_HighlightModeManager")) {
        return true;
      }
    }

    if (errorDetails.exception.toString().contains("Cannot add event after closing")) {
      // grpc-dart teardown race (e.g. the MWEB channel on litecoin): a buffered outgoing
      // frame is delivered to the http2 stream's sink after the call/channel was
      // terminated. The message alone is too generic to ignore, so require the exact
      // shape of grpc's forwarding chain: .map().map().handleError().listen(sink.add).
      final stack = errorDetails.stack.toString();
      if (stack.contains("_StreamSinkWrapper.add") &&
          stack.contains("_MapStream._handleData") &&
          stack.contains("_HandleErrorStream._handleData")) {
        return true;
      }
    }

    return false;
  }
}
