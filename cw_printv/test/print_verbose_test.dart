import 'dart:io';

import 'package:cw_printv/cw_printv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('printv_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('without a log directory nothing is written', () {
    printV('console only', file: 'explicit.log');
    expect(printVLogFiles, isEmpty);
  });

  test('default file is app.log and named files land in the log directory', () {
    final logs = '${dir.path}/logs';
    setPrintVLogDirectory(logs);
    printV('one');
    printV('two', level: LogLevel.error);
    printV('three', file: 'other.log');
    File('$logs/native.log').writeAsStringSync('not from printV\n');

    expect(printVLogFiles.map((f) => f.uri.pathSegments.last).toSet(), {'app.log', 'other.log', 'native.log'});
    final lines = File('$logs/app.log').readAsLinesSync();
    expect(lines, hasLength(2));
    expect(lines[0], contains('[INFO]'));
    expect(lines[0], endsWith(': one'));
    expect(lines[1], contains('[ERROR]'));
    expect(File('$logs/other.log').readAsStringSync(), contains(': three'));
  });

  test('defaultFile redirects lines without a file', () {
    setPrintVLogDirectory(dir.path, defaultFile: 'sp.log');
    printV('scan');
    expect(File('${dir.path}/sp.log').readAsStringSync(), contains(': scan'));
    expect(File('${dir.path}/app.log').existsSync(), isFalse);
  });
}
