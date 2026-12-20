enum SupportChatNavigation { allow, openOutside, cancel }

/// Main-frame navigations stay on the chat host. Other http(s) links leave
/// the webview so the support screen cannot be used as a general browser.
SupportChatNavigation decideSupportChatNavigation({
  required Uri? request,
  required bool isMainFrame,
  required String allowedHost,
}) {
  if (!isMainFrame) {
    return SupportChatNavigation.allow;
  }
  if (request == null) {
    return SupportChatNavigation.cancel;
  }

  final scheme = request.scheme.toLowerCase();
  // `data:` stays out: a main-frame data URI would replace the chat with
  // arbitrary HTML inside the wallet.
  if (scheme == 'about' || scheme == 'blob') {
    return SupportChatNavigation.allow;
  }
  // Chatwoot turns email addresses and phone numbers into links. Hand them to
  // the mail or phone app rather than dropping the tap.
  if (scheme == 'mailto' || scheme == 'tel') {
    return SupportChatNavigation.openOutside;
  }
  if (scheme != 'http' && scheme != 'https') {
    return SupportChatNavigation.cancel;
  }
  if (request.host.toLowerCase() == allowedHost.toLowerCase()) {
    return SupportChatNavigation.allow;
  }
  return SupportChatNavigation.openOutside;
}

/// `onCreateWindow` cannot keep a page inside this webview: returning false
/// drops the navigation. http(s) targets that would have stayed on the chat
/// host, such as a file attachment, open in the system browser instead.
SupportChatNavigation decideSupportChatPopup({
  required Uri? request,
  required String allowedHost,
}) {
  final decision = decideSupportChatNavigation(
    request: request,
    isMainFrame: true,
    allowedHost: allowedHost,
  );
  if (decision != SupportChatNavigation.allow || request == null) {
    return decision;
  }
  final scheme = request.scheme.toLowerCase();
  if (scheme == 'http' || scheme == 'https') {
    return SupportChatNavigation.openOutside;
  }
  return decision;
}

/// On Android, `onCreateWindow` often reports no URL for `window.open`: the
/// target only arrives once the new window starts loading. Such popups have
/// to be caught in a short-lived window before they can be decided.
bool supportChatPopupNeedsTarget(Uri? request) {
  if (request == null) {
    return true;
  }
  final value = request.toString();
  return value.isEmpty || value == 'about:blank';
}
