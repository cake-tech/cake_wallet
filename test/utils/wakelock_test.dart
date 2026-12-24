import "dart:async";

import "package:cake_wallet/utils/wakelock.dart";
import "package:flutter_test/flutter_test.dart";
import "package:wakelock_plus/wakelock_plus.dart";
import "package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart";

/// Behaves like the Linux plugin: every enable takes a new lock, and only the latest is released.
class _FakeWakelock extends WakelockPlusPlatformInterface {
  final Set<int> heldLocks = {};
  int _nextLock = 1;
  int? _latestLock;
  int toggles = 0;
  bool failNextToggle = false;

  @override
  Future<void> toggle({required bool enable}) async {
    toggles++;
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (failNextToggle) {
      failNextToggle = false;
      throw StateError("wakelock unavailable");
    }
    if (enable) {
      _latestLock = _nextLock++;
      heldLocks.add(_latestLock!);
    } else if (_latestLock != null) {
      heldLocks.remove(_latestLock);
      _latestLock = null;
    }
  }

  @override
  Future<bool> get enabled async => _latestLock != null;
}

void main() {
  late _FakeWakelock wakelock;

  setUp(() {
    wakelock = _FakeWakelock();
    final original = wakelockPlusPlatformInstance;
    wakelockPlusPlatformInstance = wakelock;
    addTearDown(() => wakelockPlusPlatformInstance = original);
  });

  test("enabling it again keeps a single lock", () async {
    for (var i = 0; i < 100; i++) {
      await setWakelock(enabled: true);
    }

    expect(wakelock.heldLocks, hasLength(1));
    expect(wakelock.toggles, 1);
  });

  test("calls that overlap keep a single lock", () async {
    await Future.wait([for (var i = 0; i < 100; i++) setWakelock(enabled: true)]);

    expect(wakelock.heldLocks, hasLength(1));
  });

  test("disabling it leaves no lock behind", () async {
    for (var i = 0; i < 3; i++) {
      unawaited(setWakelock(enabled: true));
      unawaited(setWakelock(enabled: true));
      await setWakelock(enabled: false);

      expect(wakelock.heldLocks, isEmpty);
    }
  });

  test("disabling it when it is off does nothing", () async {
    await setWakelock(enabled: false);

    expect(wakelock.toggles, 0);
  });

  test("a failed change is reported and doesn't block the next one", () async {
    wakelock.failNextToggle = true;

    await expectLater(setWakelock(enabled: true), throwsStateError);
    await setWakelock(enabled: true);

    expect(wakelock.heldLocks, hasLength(1));
  });
}
