import "dart:io";

import "package:cw_printv/cw_printv.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path/path.dart" as p;

void main() {
  test("deleteOldSessions removes only folders older than maxAge", () async {
    final root = Directory.systemTemp.createTempSync("logs");
    addTearDown(() => root.deleteSync(recursive: true));
    final now = DateTime.now();
    Directory session(DateTime time) =>
        Directory(p.join(root.path, "${time.millisecondsSinceEpoch}"))..createSync();
    final old = session(now.subtract(const Duration(days: 31)));
    final recent = session(now.subtract(const Duration(days: 29)));
    final logger = CakeLogger()..startSession(root.path);
    logger("hello");

    await logger.deleteOldSessions();

    expect(old.existsSync(), isFalse);
    expect(recent.existsSync(), isTrue);
    expect(Directory(logger.logDirectory!).existsSync(), isTrue);
  });
}
