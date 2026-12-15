import 'dart:io';

import 'package:cw_printv/cw_printv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late CakeLogger logger;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('printv_test');
    logger = CakeLogger();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('without a log directory nothing is written', () {
    logger('console only', file: 'explicit.log');
    expect(logger.logFiles, isEmpty);
  });

  test('default file is app.log and named files land in the log directory', () {
    final logs = '${dir.path}/logs';
    logger.setLogDirectory(logs);
    logger('one');
    logger('two', level: LogLevel.error);
    logger('three', file: 'other.log');
    File('$logs/native.log').writeAsStringSync('not from printV\n');

    expect(logger.logFiles.map((f) => f.uri.pathSegments.last).toSet(), {'app.log', 'other.log', 'native.log'});
    final lines = File('$logs/app.log').readAsLinesSync();
    expect(lines, hasLength(2));
    expect(lines[0], contains('[INFO]'));
    expect(lines[0], endsWith(': one'));
    expect(lines[1], contains('[ERROR]'));
    expect(File('$logs/other.log').readAsStringSync(), contains(': three'));
  });

  test('defaultFile redirects lines without a file', () {
    logger.setLogDirectory(dir.path, defaultFile: 'sp.log');
    logger('scan');
    expect(File('${dir.path}/sp.log').readAsStringSync(), contains(': scan'));
    expect(File('${dir.path}/app.log').existsSync(), isFalse);
  });

  test('log lines name the calling file and function', () {
    logger.setLogDirectory(dir.path);
    void caller() => logger('traced');
    caller();
    expect(File('${dir.path}/app.log').readAsStringSync(), contains('print_verbose_test.dart#'));
  });
}
