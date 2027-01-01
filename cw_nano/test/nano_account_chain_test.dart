import "dart:async";

import "package:cw_nano/nano_account_chain.dart";
import "package:cw_nano/nano_pow.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  test("tasks run one at a time, in order", () async {
    final chain = NanoAccountChain();
    final log = <String>[];
    final gate = Completer<void>();
    final first = chain.run(() async {
      log.add("first start");
      await gate.future;
      log.add("first end");
      return 1;
    });
    final second = chain.run(() async {
      log.add("second");
      return 2;
    });
    await Future<void>.delayed(Duration.zero);
    expect(log, ["first start"]);
    gate.complete();
    expect(await first, 1);
    expect(await second, 2);
    expect(log, ["first start", "first end", "second"]);
  });

  test("a call from inside a task runs directly", () async {
    final chain = NanoAccountChain();
    final result = await chain
        .run(() async => await chain.run(() async => "inner") + " outer")
        .timeout(const Duration(seconds: 2));
    expect(result, "inner outer");
  });

  test("a task queued behind another does not run between its steps", () async {
    final chain = NanoAccountChain();
    final log = <String>[];
    final gate = Completer<void>();
    final send = chain.run(() async {
      log.add("output 1");
      await gate.future;
      await chain.run(() async => log.add("output 2"));
    });
    final receive = chain.run(() async => log.add("receive"));
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await send;
    await receive;
    expect(log, ["output 1", "output 2", "receive"]);
  });

  test("a failed task does not block the next one", () async {
    final chain = NanoAccountChain();
    final failed = chain.run<int>(() async => throw StateError("node down"));
    await expectLater(failed, throwsStateError);
    expect(await chain.run(() async => 3), 3);
  });

  test("tasks queued before cancelQueued never run", () async {
    final chain = NanoAccountChain();
    final gate = Completer<void>();
    var ran = false;
    final running = chain.run(() => gate.future);
    final queued = chain.run(() async => ran = true);
    await Future<void>.delayed(Duration.zero);
    chain.cancelQueued();
    gate.complete();
    await running;
    await expectLater(queued, throwsA(isA<NanoPowCancelled>()));
    expect(ran, isFalse);
    expect(await chain.run(() async => "after"), "after");
  });
}
