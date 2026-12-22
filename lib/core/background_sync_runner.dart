import "package:cw_core/utils/print_verbose.dart";

/// Log sink for [runBackgroundSync]. Injectable so tests can capture output
/// without touching the real logger.
typedef BackgroundSyncLog = void Function(String message, {LogLevel level});

/// Runs one background sync entrypoint with failure logging.
///
/// [mark] returns true when another live sync already owns the lock, in
/// which case [body] is skipped. [finish] runs exactly once on every path:
/// success, already-in-progress, [mark] throwing, [body] throwing, and
/// [finish] itself throwing (which is logged, never rethrown, and never
/// masks an earlier failure).
///
/// Always calling [finish] is safe with flutter_daemon c5c8818 (the ref
/// pinned in pubspec.lock): `BackgroundSyncLock.finish()` schedules engine
/// teardown and then either releases the lock this instance acquired or,
/// when it does not own the lock, only signals `backgroundSyncComplete` to
/// its own worker. It never releases or kills another sync's lock, and
/// skipping it would leave this worker waiting for its full timeout.
///
/// Failures are logged as stage + error runtime type + at most five
/// sanitized stack frames. The error message is never logged, since it can
/// embed node URIs, credentials, or wallet names.
Future<void> runBackgroundSync({
  required Future<bool> Function() mark,
  required Future<void> Function() body,
  required Future<void> Function() finish,
  BackgroundSyncLog? log,
}) async {
  final logFn = log ?? printV;
  var stage = "mark";
  try {
    _safeLog(logFn, "Background sync stage=mark");
    if (await mark()) {
      _safeLog(logFn, "Background sync already in progress");
      return;
    }
    stage = "body";
    _safeLog(logFn, "Background sync stage=body");
    await body();
    _safeLog(logFn, "Background sync completed");
  } catch (error, stackTrace) {
    _safeLog(
      logFn,
      "Background sync failed stage=$stage error=${error.runtimeType}",
      level: LogLevel.error,
    );
    final frames = sanitizedBackgroundSyncStackFrames(stackTrace);
    if (frames.isNotEmpty) {
      _safeLog(logFn, "Background sync stack: ${frames.join(" | ")}", level: LogLevel.error);
    }
  } finally {
    try {
      await finish();
    } catch (error, stackTrace) {
      _safeLog(
        logFn,
        "Background sync failed stage=finish error=${error.runtimeType}",
        level: LogLevel.error,
      );
      final frames = sanitizedBackgroundSyncStackFrames(stackTrace);
      if (frames.isNotEmpty) {
        _safeLog(logFn, "Background sync stack: ${frames.join(" | ")}", level: LogLevel.error);
      }
    }
  }
}

/// Extracts at most [maxFrames] stack frames as `function (file.dart:line)`.
///
/// Only identifier-shaped function names and `.dart` file basenames with a
/// line number survive; anything else is dropped or replaced, so arguments,
/// URIs, credentials, and absolute paths cannot leak through the stack.
List<String> sanitizedBackgroundSyncStackFrames(StackTrace stackTrace, {int maxFrames = 5}) {
  final framePattern = RegExp(r"^#\d+\s+(.+?)\s+\((.+)\)$");
  final functionPattern = RegExp(r"^[A-Za-z_$][A-Za-z0-9_$.<>]*$");
  final locationPattern = RegExp(r"^[A-Za-z0-9_.\-]+\.dart:\d+(:\d+)?$");
  final frames = <String>[];
  for (final line in stackTrace.toString().split("\n")) {
    if (frames.length >= maxFrames) break;
    final match = framePattern.firstMatch(line.trim());
    if (match == null) continue;
    final function = match.group(1)!;
    final location = match.group(2)!.split("/").last;
    if (!locationPattern.hasMatch(location)) continue;
    final safeFunction = functionPattern.hasMatch(function) ? function : "<frame>";
    frames.add("$safeFunction ($location)");
  }
  return frames;
}

void _safeLog(BackgroundSyncLog log, String message, {LogLevel level = LogLevel.info}) {
  try {
    log(message, level: level);
  } catch (_) {
    // Logging must never break the sync or skip finish.
  }
}
