import "package:wakelock_plus/wakelock_plus.dart";

Future<void> _lastChange = Future.value();

/// Turns the screen wakelock on or off, and does nothing if it is already in that state.
///
/// On Linux every [WakelockPlus.enable] call takes a new lock and only the latest one can be
/// released, so enabling it twice leaves a lock behind until the app is closed.
///
/// Changes run one after another, so two calls can't both see the wakelock as off and enable it.
Future<void> setWakelock({required bool enabled}) {
  final change = _lastChange.then((_) async {
    if (await WakelockPlus.enabled != enabled) {
      await WakelockPlus.toggle(enable: enabled);
    }
  });
  // A failed change is reported to its caller and must not block the next one.
  _lastChange = change.catchError((_) {});
  return change;
}
