import "package:cw_nano/nano_account_history.dart";
import "package:flutter_test/flutter_test.dart";

/// A fake node that answers `account_history` with [pageSize] entries per call
/// and a `previous` hash whenever the account chain goes on, like a real node.
class _FakeNode {
  _FakeNode(this.entryCount, {this.pageSize = 100});

  final int entryCount;
  final int pageSize;
  final List<String?> requestedHeads = [];

  String _hash(int height) => height.toRadixString(16).padLeft(64, "0").toUpperCase();

  Future<Map<String, dynamic>> fetchPage(String? head) async {
    requestedHeads.add(head);
    if (entryCount == 0) {
      return {"error": "Account not found"};
    }

    // newest first, as the node returns it
    final start = head == null ? entryCount : int.parse(head, radix: 16);
    final end = start - pageSize < 0 ? 0 : start - pageSize;
    final history = [
      for (var height = start; height > end; height--)
        {"type": "receive", "hash": _hash(height), "height": "$height"},
    ];

    return {"history": history, if (end > 0) "previous": _hash(end)};
  }
}

void main() {
  test("returns every entry when the history spans several pages", () async {
    final node = _FakeNode(250);

    final history = await fetchFullAccountHistory(node.fetchPage);

    expect(history.length, 250);
    expect(history.first["height"], "250");
    expect(history.last["height"], "1");
    expect(history.map((entry) => entry["hash"]).toSet().length, 250);
    expect(node.requestedHeads.length, 3);
    expect(node.requestedHeads.first, isNull);
  });

  test("makes a single request when the history fits in one page", () async {
    final node = _FakeNode(42);

    final history = await fetchFullAccountHistory(node.fetchPage);

    expect(history.length, 42);
    expect(node.requestedHeads, [null]);
  });

  test("returns an empty list for an unopened account", () async {
    final node = _FakeNode(0);

    expect(await fetchFullAccountHistory(node.fetchPage), isEmpty);
    expect(node.requestedHeads, [null]);
  });

  test("stops when the node keeps answering with the same previous hash", () async {
    var calls = 0;

    final history = await fetchFullAccountHistory((head) async {
      calls++;
      return {
        "history": [
          {"type": "send", "hash": "A", "height": "1"},
        ],
        "previous": "B",
      };
    });

    expect(calls, 2);
    expect(history.length, 2);
  });

  test("throws when a later page fails instead of returning a partial history", () async {
    final node = _FakeNode(250);

    Future<Map<String, dynamic>> fetchPage(String? head) async {
      if (head != null) {
        node.requestedHeads.add(head);
        return {"error": "Too many requests"};
      }
      return node.fetchPage(head);
    }

    await expectLater(fetchFullAccountHistory(fetchPage), throwsA(isA<StateError>()));
    expect(node.requestedHeads.length, 2);
  });
}
