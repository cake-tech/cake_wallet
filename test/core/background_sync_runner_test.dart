import "package:cake_wallet/core/background_sync_runner.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter_test/flutter_test.dart";

// If any of this reaches a log line, the scrubbing has failed.
const _sentinel = "sentinel-wallet abcdefghij.onion credential-hunter2 amount-1.2345";

void main() {
  group("runBackgroundSync", () {
    late List<String> logs;

    void capture(String message, {LogLevel level = LogLevel.info}) => logs.add(message);

    setUp(() => logs = <String>[]);

    test("success runs mark, body, finish exactly once each, in order", () async {
      final calls = <String>[];
      await runBackgroundSync(
        mark: () async {
          calls.add("mark");
          return false;
        },
        body: () async => calls.add("body"),
        finish: () async => calls.add("finish"),
        log: capture,
      );
      expect(calls, ["mark", "body", "finish"]);
      expect(logs.join("\n"), contains("Background sync completed"));
    });

    test("already in progress skips body and still finishes once", () async {
      var bodyCalls = 0;
      var finishCalls = 0;
      await runBackgroundSync(
        mark: () async => true,
        body: () async => bodyCalls++,
        finish: () async => finishCalls++,
        log: capture,
      );
      expect(bodyCalls, 0);
      expect(finishCalls, 1);
      expect(logs.join("\n"), contains("already in progress"));
    });

    test("mark throwing finishes once, skips body, logs no sentinel", () async {
      var bodyCalls = 0;
      var finishCalls = 0;
      await runBackgroundSync(
        mark: () async => throw StateError(_sentinel),
        body: () async => bodyCalls++,
        finish: () async => finishCalls++,
        log: capture,
      );
      expect(bodyCalls, 0);
      expect(finishCalls, 1);
      final joined = logs.join("\n");
      expect(joined, contains("stage=mark"));
      expect(joined, contains("StateError"));
      expect(joined, isNot(contains("sentinel-wallet")));
      expect(joined, isNot(contains(".onion")));
      expect(joined, isNot(contains("credential-hunter2")));
    });

    test("body throwing finishes once, logs stage/type/frames, and does not propagate",
        () async {
      var finishCalls = 0;
      // The entrypoint must not throw: failures are logged, not rethrown.
      await expectLater(
          runBackgroundSync(
            mark: () async => false,
            body: () async => throw StateError(_sentinel),
            finish: () async => finishCalls++,
            log: capture,
          ),
          completes);
      expect(finishCalls, 1);
      final joined = logs.join("\n");
      expect(joined, contains("stage=body"));
      expect(joined, contains("StateError"));
      expect(joined, isNot(contains("sentinel-wallet")));
      expect(joined, isNot(contains(".onion")));
      expect(joined, isNot(contains("credential-hunter2")));
      expect(joined, isNot(contains("amount-1.2345")));
      final stackLine = logs.singleWhere((line) => line.contains("Background sync stack:"));
      expect(stackLine.split(" | ").length, lessThanOrEqualTo(5));
    });

    test("finish throwing after success does not throw and runs once", () async {
      var finishCalls = 0;
      await runBackgroundSync(
        mark: () async => false,
        body: () async {},
        finish: () async {
          finishCalls++;
          throw StateError(_sentinel);
        },
        log: capture,
      );
      expect(finishCalls, 1);
      final joined = logs.join("\n");
      expect(joined, contains("stage=finish"));
      expect(joined, isNot(contains(".onion")));
      expect(joined, isNot(contains("credential-hunter2")));
    });

    test("body and finish both throwing logs primary first, finish once", () async {
      var finishCalls = 0;
      await runBackgroundSync(
        mark: () async => false,
        body: () async => throw StateError(_sentinel),
        finish: () async {
          finishCalls++;
          throw ArgumentError(_sentinel);
        },
        log: capture,
      );
      expect(finishCalls, 1);
      final joined = logs.join("\n");
      expect(joined.indexOf("stage=body"), lessThan(joined.indexOf("stage=finish")));
      expect(joined, contains("ArgumentError"));
      expect(joined, isNot(contains(".onion")));
      expect(joined, isNot(contains("credential-hunter2")));
    });

    test("a throwing log sink never skips finish", () async {
      var finishCalls = 0;
      await runBackgroundSync(
        mark: () async => false,
        body: () async => throw StateError(_sentinel),
        finish: () async => finishCalls++,
        log: (message, {level = LogLevel.info}) => throw StateError("log sink down"),
      );
      expect(finishCalls, 1);
    });
  });

  group("sanitizedBackgroundSyncStackFrames", () {
    test("caps at 5 frames, keeps basename only, drops raw lines", () {
      final stack = StackTrace.fromString(
        [
          "StateError: $_sentinel",
          for (var i = 0; i < 10; i++)
            "#$i      Foo.bar$i (package:cake_wallet/core/file_$i.dart:${10 + i}:3)",
          "<asynchronous suspension>",
        ].join("\n"),
      );
      final frames = sanitizedBackgroundSyncStackFrames(stack);
      expect(frames.length, 5);
      expect(frames.first, "Foo.bar0 (file_0.dart:10:3)");
      expect(frames.join("\n"), isNot(contains("package:")));
      expect(frames.join("\n"), isNot(contains(".onion")));
    });

    test("drops frames whose location is not a dart file and line", () {
      final stack = StackTrace.fromString(
        "#0      Foo.bar (https://abcdefghij.onion/credential-hunter2)\n"
        "#1      Foo.baz (/home/someone/secret.dart:7:1)",
      );
      final frames = sanitizedBackgroundSyncStackFrames(stack);
      expect(frames, ["Foo.baz (secret.dart:7:1)"]);
    });
  });
}
