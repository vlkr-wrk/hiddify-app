import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/logger/diagnostic_journal.dart';
import 'package:logging/logging.dart';

void main() {
  late Directory dir;
  late DiagnosticJournal journal;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('diagnostic-journal-');
    journal = DiagnosticJournal(maxFileBytes: 1024, archiveCount: 2);
    journal.start(dir, observeRoot: false, heartbeat: false);
    journal.setLevel(Level.FINEST);
  });
  tearDown(() async {
    await journal.close();
    dir.deleteSync(recursive: true);
  });
  test('routing checkpoint survives and report never contains free-form secrets', () async {
    journal.event(DiagnosticEvent.routingEnter);
    journal.recordLog(LogRecord(Level.FINEST,
      'router: match[3] domain=secret.example => route(direct) PrivateKey=SECRET_123',
      'core.core'));
    journal.observeOutbound('SECRET_SERVER_TAG', 10, true);
    final text = (await journal.exportReport()).readAsStringSync();
    expect(text, contains('routingEnter'));
    expect(text, contains('"outbound":"direct"'));
    expect(text, contains('"rule":3'));
    expect(text, isNot(contains('SECRET')));
    expect(text, isNot(contains('secret.example')));
    for (final line in const LineSplitter().convert(text)) {
      expect(jsonDecode(line), isA<Map<String, dynamic>>());
    }
  });
  test('rotation limits retained files and preserves newest events', () {
    for (var i = 0; i < 80; i++) {
      journal.event(DiagnosticEvent.routingEnter, value: i);
    }
    final files = dir.listSync().whereType<File>().toList();
    expect(files.length, lessThanOrEqualTo(3));
    expect(files.every((f) => f.lengthSync() <= 1024), isTrue);
    expect(File('${dir.path}/journal-v1.jsonl').readAsStringSync(), contains('"value":79'));
  });
  test('restart records missing exit marker and skips a truncated or foreign line', () async {
    journal.event(DiagnosticEvent.routingEnter);
    await journal.close();
    final live = File('${dir.path}/journal-v1.jsonl');
    live.writeAsStringSync('{"password":"SECRET" }\n{"incomplete":', mode: FileMode.append);
    journal = DiagnosticJournal(maxFileBytes: 1024, archiveCount: 2);
    journal.start(dir, observeRoot: false, heartbeat: false);
    final text = (await journal.exportReport()).readAsStringSync();
    expect(text, contains('previousRunUnclosed'));
    expect(text, isNot(contains('SECRET')));
    expect(text, isNot(contains('incomplete')));
    for (final line in const LineSplitter().convert(text)) {
      expect(jsonDecode(line), isA<Map<String, dynamic>>());
    }
  });
  test('orderly exit marker does not imply an unclosed session', () async {
    journal.event(DiagnosticEvent.runExitReady);
    await journal.close();
    journal = DiagnosticJournal(maxFileBytes: 1024, archiveCount: 2);
    journal.start(dir, observeRoot: false, heartbeat: false);
    final text = (await journal.exportReport()).readAsStringSync();
    expect(text, isNot(contains('previousRunUnclosed')));
  });
  test('debug floor excludes trace but preserves errors', () async {
    journal.setLevel(Level.FINE);
    journal.recordLog(LogRecord(Level.FINEST, 'trace', 'core.core'));
    journal.recordLog(LogRecord(Level.SEVERE, 'password=secret', 'app.uncaught'));
    final text = (await journal.exportReport()).readAsStringSync();
    expect(text, isNot(contains('"level":"TRACE"')));
    expect(text, contains('"event":"applicationError"'));
    expect(text, isNot(contains('password')));
  });
}
