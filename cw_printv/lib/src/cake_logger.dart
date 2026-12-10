import "dart:async";
import "dart:io";

import "package:archive/archive_io.dart";
import "package:cw_printv/src/custom_trace.dart";
import "package:flutter/foundation.dart";
import "package:path/path.dart" as p;
import "package:path_provider/path_provider.dart";

enum LogLevel { info, debug, warn, error }

final printV = CakeLogger();

class CakeLogger {
  String? _logDirectory;
  String _defaultLogFile = "app.log";

  String? get logDirectory => _logDirectory;

  List<File> get logFiles {
    if (_logDirectory == null || !Directory(_logDirectory!).existsSync()) {
      return [];
    }
    return Directory(_logDirectory!).listSync().whereType<File>().toList();
  }

  void setLogDirectory(String dir, {String defaultFile = "app.log"}) {
    try {
      Directory(dir).createSync(recursive: true);
    } catch (e) {
      // saving logs will be broken... there's not much we can do here.
    }
    _logDirectory = dir;
    _defaultLogFile = defaultFile;
  }

  void startSession(String logsRoot) {
    if (_logDirectory != null) {
      return;
    }
    setLogDirectory("$logsRoot/${DateTime.now().millisecondsSinceEpoch}");
  }

  List<Directory> get sessions {
    if (_logDirectory == null) {
      return [];
    }
    final root = Directory(_logDirectory!).parent;
    if (!root.existsSync()) {
      return [];
    }
    return root
        .listSync()
        .whereType<Directory>()
        .where((dir) => int.tryParse(p.basename(dir.path)) != null)
        .toList()
      ..sort((a, b) => sessionTime(b).compareTo(sessionTime(a)));
  }

  Future<void> deleteOldSessions({Duration maxAge = const Duration(days: 30)}) async {
    final cutoff = DateTime.now().subtract(maxAge);
    for (final session in sessions) {
      if (session.path == _logDirectory || !sessionTime(session).isBefore(cutoff)) {
        continue;
      }
      try {
        await session.delete(recursive: true);
      } catch (e) {
        call("Unable to delete old logs ${session.path}: $e", level: LogLevel.warn);
      }
    }
  }

  static DateTime sessionTime(Directory session) =>
      DateTime.fromMillisecondsSinceEpoch(int.parse(p.basename(session.path)));

  static List<File> sessionFiles(Directory session) =>
      session.listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path));

  static Future<File> zip(List<File> files) async {
    final zipPath = "${(await getTemporaryDirectory()).path}/logs.zip";
    final encoder = ZipFileEncoder()..create(zipPath);
    for (final file in files) {
      await encoder.addFile(file);
    }
    await encoder.close();
    return File(zipPath);
  }

  Future<File> zipAll() async {
    final zipPath = "${(await getTemporaryDirectory()).path}/all_logs.zip";
    final encoder = ZipFileEncoder()..create(zipPath);
    if (_logDirectory != null) {
      await encoder.addDirectory(Directory(_logDirectory!).parent, includeDirName: false);
    }
    await encoder.close();
    return File(zipPath);
  }

  // StackTrace.current must be taken here: CustomTrace reads the caller from the frame right above call()
  void call(
    dynamic content, {
    String? file,
    LogLevel level = LogLevel.info,
  }) {
    final programInfo = CustomTrace(StackTrace.current);
    final bool notSavable = (_logDirectory == null);
    final logLine =
        "${notSavable ? "[NOT SAVED] " : ""}[${level.name.toUpperCase()}] ${programInfo.fileName}#${programInfo.lineNumber}:${programInfo.columnNumber} ${programInfo.callerFunctionName}: $content";

    print(logLine);

    if (notSavable) {
      return;
    }
    final path = "$_logDirectory/${file ?? _defaultLogFile}";

    try {
      File(path).writeAsStringSync(
        "${DateTime.now().toUtc().toIso8601String()} $logLine\n",
        mode: FileMode.append,
      );
    } catch (e) {
      if (kDebugMode) {
        print("Unable to write log file $path (printV): $e");
      }
    }
  }
}
