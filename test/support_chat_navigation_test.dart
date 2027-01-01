import 'package:cake_wallet/src/screens/support_chat/support_chat_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const chatHost = 'app.chatwoot.com';

  test('keeps the chat widget on its own host', () {
    final decision = decideSupportChatNavigation(
      request: Uri.parse('https://app.chatwoot.com/widget?website_token=abc'),
      isMainFrame: true,
      allowedHost: chatHost,
    );

    expect(decision, SupportChatNavigation.allow);
  });

  test('sends a link off the chat host to the system browser', () {
    final decision = decideSupportChatNavigation(
      request: Uri.parse('https://www.chatwoot.com'),
      isMainFrame: true,
      allowedHost: chatHost,
    );

    expect(decision, SupportChatNavigation.openOutside);
  });

  test('sends a merchant site linked from chat to the system browser', () {
    final decision = decideSupportChatNavigation(
      request: Uri.parse('https://www.youtube.com/watch?v=1'),
      isMainFrame: true,
      allowedHost: chatHost,
    );

    expect(decision, SupportChatNavigation.openOutside);
  });

  test('lets the widget load subframes and blank documents', () {
    expect(
      decideSupportChatNavigation(
        request: Uri.parse('https://www.chatwoot.com/packs/js/sdk.js'),
        isMainFrame: false,
        allowedHost: chatHost,
      ),
      SupportChatNavigation.allow,
    );
    expect(
      decideSupportChatNavigation(
        request: Uri.parse('about:blank'),
        isMainFrame: true,
        allowedHost: chatHost,
      ),
      SupportChatNavigation.allow,
    );
  });

  test('opens a same-host popup outside the webview', () {
    final decision = decideSupportChatPopup(
      request: Uri.parse('https://app.chatwoot.com/rails/active_storage/blobs/redirect/abc/file.png'),
      allowedHost: chatHost,
    );

    expect(decision, SupportChatNavigation.openOutside);
  });

  test('still drops a javascript popup', () {
    final decision = decideSupportChatPopup(
      request: Uri.parse('javascript:alert(1)'),
      allowedHost: chatHost,
    );

    expect(decision, SupportChatNavigation.cancel);
  });

  test('drops non-http schemes instead of navigating to them', () {
    final decision = decideSupportChatNavigation(
      request: Uri.parse('javascript:alert(1)'),
      isMainFrame: true,
      allowedHost: chatHost,
    );

    expect(decision, SupportChatNavigation.cancel);
  });

  test('does not let a main-frame data URI replace the chat', () {
    final decision = decideSupportChatNavigation(
      request: Uri.parse('data:text/html,<h1>hi</h1>'),
      isMainFrame: true,
      allowedHost: chatHost,
    );

    expect(decision, SupportChatNavigation.cancel);
  });

  test('hands mailto and tel links to the system', () {
    expect(
      decideSupportChatNavigation(
        request: Uri.parse('mailto:support@cakewallet.com'),
        isMainFrame: true,
        allowedHost: chatHost,
      ),
      SupportChatNavigation.openOutside,
    );
    expect(
      decideSupportChatNavigation(
        request: Uri.parse('tel:+15551234567'),
        isMainFrame: true,
        allowedHost: chatHost,
      ),
      SupportChatNavigation.openOutside,
    );
  });

  test('waits for the target of a popup that arrives without a URL', () {
    expect(supportChatPopupNeedsTarget(null), isTrue);
    expect(supportChatPopupNeedsTarget(Uri.parse('')), isTrue);
    expect(supportChatPopupNeedsTarget(Uri.parse('about:blank')), isTrue);
    expect(
      supportChatPopupNeedsTarget(
        Uri.parse('https://app.chatwoot.com/rails/active_storage/blobs/redirect/abc/file.png'),
      ),
      isFalse,
    );
  });
}
