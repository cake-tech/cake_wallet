import "dart:io";

import "package:breez_sdk_spark_flutter/breez_sdk_spark.dart";
import "package:cw_core/utils/print_verbose.dart";

final _commentInUrl = RegExp(r"(?<=[?&]comment=)[^&\s]*");
final _commentInDebugOutput = RegExp(r'(?<=comment"?: (?:Some|String)\(")(?:[^"\\]|\\.)*(?=")');

String redactPaymentComments(String logLine) =>
    logLine.replaceAll(_commentInUrl, "<redacted>").replaceAll(_commentInDebugOutput, "<redacted>");

class BreezFileLogger implements Logger {
  const BreezFileLogger(this.logFile);

  final File logFile;

  @override
  void log(LogEntry logEntry) {
    try {
      if (!logFile.existsSync()) {
        logFile.createSync(recursive: true);
      }
      final line = redactPaymentComments(logEntry.line);
      logFile.writeAsStringSync(
        "${DateTime.now().toUtc().toIso8601String()} [${logEntry.level}] $line\n",
        mode: FileMode.append,
      );
    } catch (e) {
      printV("Failed to write to log: $e");
    }
  }
}
