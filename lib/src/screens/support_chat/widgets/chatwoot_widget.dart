import "dart:convert";

import "package:cake_wallet/core/secure_storage.dart";
import "package:cake_wallet/src/screens/support_chat/support_chat_navigation.dart";
import "package:flutter/material.dart";
import "package:flutter_inappwebview/flutter_inappwebview.dart";
import "package:url_launcher/url_launcher.dart";

const chatwootCookieKey = "chatwootCookie";

class ChatwootWidget extends StatefulWidget {
  const ChatwootWidget(
    this.secureStorage, {
    required this.supportUrl,
    required this.appVersion,
    required this.fiatApiMode,
    required this.walletType,
    required this.walletSyncState,
    required this.builtInTorState,
  });

  final SecureStorage secureStorage;
  final String supportUrl;
  final String appVersion;
  final String fiatApiMode;
  final String walletType;
  final String walletSyncState;
  final String builtInTorState;

  @override
  ChatwootWidgetState createState() => ChatwootWidgetState();
}

class ChatwootWidgetState extends State<ChatwootWidget> {
  final GlobalKey _webViewKey = GlobalKey();

  String get _allowedHost => Uri.parse(widget.supportUrl).host;

  Future<NavigationActionPolicy> _policyFor(Uri? url, {required bool isMainFrame}) async {
    final decision = decideSupportChatNavigation(
      request: url,
      isMainFrame: isMainFrame,
      allowedHost: _allowedHost,
    );
    if (decision == SupportChatNavigation.openOutside && url != null) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
    if (decision == SupportChatNavigation.allow) {
      return NavigationActionPolicy.ALLOW;
    }
    return NavigationActionPolicy.CANCEL;
  }

  /// Android hands `window.open` popups over without a URL. Take the popup
  /// into a headless window, read the URL it starts loading, apply the usual
  /// popup rule to it and close the window again.
  void _catchPopupTarget(int windowId) {
    late final HeadlessInAppWebView popup;

    Future<void> finish(Uri? target) async {
      // Each popup is decided once. It also leaves the list when the chat
      // screen closes, which ends it here too.
      if (!_popups.remove(popup)) return;
      final decision = decideSupportChatPopup(
        request: target,
        allowedHost: _allowedHost,
      );
      if (decision == SupportChatNavigation.openOutside && target != null) {
        await launchUrl(target, mode: LaunchMode.externalApplication);
      }
      await popup.dispose();
    }

    popup = HeadlessInAppWebView(
      windowId: windowId,
      initialSettings: InAppWebViewSettings(useShouldOverrideUrlLoading: true),
      shouldOverrideUrlLoading: (controller, navigationAction) async {
        final target = navigationAction.request.url;
        // Let the blank first load through: cancelling it can stop the
        // popup from ever navigating to its real target.
        if (supportChatPopupNeedsTarget(target)) {
          return NavigationActionPolicy.ALLOW;
        }
        await finish(target);
        return NavigationActionPolicy.CANCEL;
      },
      onLoadStart: (controller, target) async {
        if (!supportChatPopupNeedsTarget(target)) {
          await finish(target);
        }
      },
    );
    _popups.add(popup);
    popup.run();

    // A popup that never names a target is closed rather than left running.
    Future.delayed(const Duration(seconds: 10), () => finish(null));
  }

  final List<HeadlessInAppWebView> _popups = [];

  @override
  void dispose() {
    for (final popup in _popups) {
      popup.dispose();
    }
    _popups.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
        key: _webViewKey,
        initialSettings: InAppWebViewSettings(
          transparentBackground: true,
          useShouldOverrideUrlLoading: true,
          supportMultipleWindows: true,
        ),
        initialUrlRequest: URLRequest(url: WebUri(widget.supportUrl)),
        shouldOverrideUrlLoading: (controller, navigationAction) {
          return _policyFor(
            navigationAction.request.url,
            isMainFrame: navigationAction.isForMainFrame,
          );
        },
        onCreateWindow: (controller, createWindowAction) async {
          final url = createWindowAction.request.url;
          if (supportChatPopupNeedsTarget(url)) {
            _catchPopupTarget(createWindowAction.windowId);
            return true;
          }
          final decision = decideSupportChatPopup(
            request: url,
            allowedHost: _allowedHost,
          );
          if (decision == SupportChatNavigation.openOutside && url != null) {
            await launchUrl(url, mode: LaunchMode.externalApplication);
          }
          return false;
        },
        onWebViewCreated: (controller) {
          controller.addWebMessageListener(
            WebMessageListener(
              jsObjectName: "ReactNativeWebView",
              onPostMessage: (message, sourceOrigin, isMainFrame, replyProxy) {
                final shortenedMessage = message?.data.toString().substring(16);
                if (shortenedMessage != null && _isJsonString(shortenedMessage)) {
                  final parsedMessage = jsonDecode(shortenedMessage);
                  final eventType = parsedMessage["event"];
                  if (eventType == "loaded") {
                    final authToken = parsedMessage["config"]["authToken"];
                    _storeCookie(authToken as String);
                    _setCustomAttributes(controller, {
                      "app_version": widget.appVersion,
                      "fiat_api_mode": widget.fiatApiMode,
                      "wallet_type": widget.walletType,
                      "wallet_sync_state": widget.walletSyncState,
                      "built_in_tor": widget.builtInTorState,
                    });
                  }
                }
              },
            ),
          );
        },
      );

  bool _isJsonString(String str) {
    try {
      jsonDecode(str);
    } catch (e) {
      return false;
    }
    return true;
  }

  /// Add additional contact attributes to the chatwoot chat.
  /// IMPORTANT: You have to add the attribute key in the chatwoot settings
  ///            under: settings/custom-attributes
  Future<void> _setCustomAttributes(
    InAppWebViewController controller,
    Map<String, dynamic> customAttributes,
  ) {
    final attributeObject = {
      "event": "set-custom-attributes",
      "customAttributes": customAttributes,
    };
    final message = "chatwoot-widget:${jsonEncode(attributeObject)}";
    return controller.evaluateJavascript(
      source: 'window.postMessage(${jsonEncode(message)}, "*");',
    );
  }

  Future<void> _storeCookie(String value) =>
      widget.secureStorage.write(key: chatwootCookieKey, value: value);
}
