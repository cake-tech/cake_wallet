import "dart:async";
import "dart:io";

import "package:archive/archive_io.dart";
import "package:cw_printv/src/print_verbose.dart";
import "package:path/path.dart" as p;
import "package:path_provider/path_provider.dart";

void startPrintVSession(String logsRoot) {
  if (printVLogDirectory != null) return;
  setPrintVLogDirectory("$logsRoot/${DateTime.now().millisecondsSinceEpoch}");
}

List<Directory> get logSessions {
  if (printVLogDirectory == null) return [];
  final root = Directory(printVLogDirectory!).parent;
  if (!root.existsSync()) return [];
  return root
      .listSync()
      .whereType<Directory>()
      .where((dir) => int.tryParse(p.basename(dir.path)) != null)
      .toList()
    ..sort((a, b) => logSessionTime(b).compareTo(logSessionTime(a)));
}

Future<void> deleteOldLogSessions({Duration maxAge = const Duration(days: 30)}) async {
  final cutoff = DateTime.now().subtract(maxAge);
  for (final session in logSessions) {
    if (session.path == printVLogDirectory || !logSessionTime(session).isBefore(cutoff)) {
      continue;
    }
    try {
      await session.delete(recursive: true);
    } catch (e) {
      printV("Unable to delete old logs ${session.path}: $e", level: LogLevel.warn);
    }
  }
}

DateTime logSessionTime(Directory session) =>
    DateTime.fromMillisecondsSinceEpoch(int.parse(p.basename(session.path)));

List<File> logFilesIn(Directory session) =>
    session.listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path));

Future<File> zipLogFiles(List<File> files) async {
  final zipPath = "${(await getTemporaryDirectory()).path}/logs.zip";
  final encoder = ZipFileEncoder()..create(zipPath);
  for (final file in files) {
    await encoder.addFile(file);
  }
  await encoder.close();
  return File(zipPath);
}
