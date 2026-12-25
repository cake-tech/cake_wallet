/// Requests one page of `account_history`, starting at [head] or at the
/// account frontier when [head] is null, and returns the decoded response.
typedef NanoAccountHistoryPageFetcher = Future<Map<String, dynamic>> Function(String? head);

/// Collects the whole `account_history` of an account, newest entry first.
///
/// Throws a [StateError] when a page after the first one comes back without a
/// `history` list, so a partial history is never returned as complete.
///
/// A node returns at most `count` entries per call. When the account chain goes
/// on, the response also carries a `previous` hash, which must be sent back as
/// `head` to get the next (older) page.
Future<List<dynamic>> fetchFullAccountHistory(NanoAccountHistoryPageFetcher fetchPage) async {
  final history = <dynamic>[];
  final requestedHeads = <String>{};
  String? head;

  while (true) {
    final data = await fetchPage(head);
    if (head != null && data["history"] is! List) {
      // A later page that failed (rate limit, node error) must not be taken for
      // the end of the chain, or the older transactions would be dropped silently.
      throw StateError("account_history failed after ${history.length} entries: ${data["error"]}");
    }
    final page = data["history"] is List ? data["history"] as List<dynamic> : <dynamic>[];
    history.addAll(page);

    final previous = data["previous"];
    if (page.isEmpty || previous is! String || previous.isEmpty || !requestedHeads.add(previous)) {
      return history;
    }
    head = previous;
  }
}
