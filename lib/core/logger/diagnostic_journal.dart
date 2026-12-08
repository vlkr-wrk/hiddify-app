// SmartSplitVPN local diagnostics. No raw messages, keys, URLs, profile names,
// configuration payloads or stack text are written into the structured journal.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

enum DiagnosticEvent {
  runStart, previousRunUnclosed, runExitRequested, runExitReady, nativeCrashObserved, heartbeat, uiStallRecovered, suppressedRecords, navigation,
  routingEnter, routingFirstFrame, rulesReadBegin, rulesReadEnd, rulesReadFailed,
  ruleAction, ruleWriteBegin, ruleWriteEnd, ruleWriteFailed, defaultProxySelected,
  connectionToggle, reconnectRequested, connectionAbort, serverSelectionRequested,
  serverChanged, serverHealthChanged, bootstrapBegin, bootstrapEnd, bootstrapError,
  engineEvent, applicationEvent, applicationError, reportRequested
}

enum _Source { boot, ui, app, connection, core, service, config, other }
enum _Cause { unknown, timeout, permission, dns, wireguard, rule, connection, health }
enum _Outbound { unknown, direct, wireguard, other }
enum _Match { unknown, domain, process, ip, ruleSet, protocol, network }
enum _Page { unknown, home, profiles, settings, routing, logs, about, intro }
enum _Action { unknown, start, stop, restart, reload, select, retry, streamEnded, setup, connect, disconnect }

final diagnosticJournal = DiagnosticJournal();

class DiagnosticJournal {
  DiagnosticJournal({this.maxFileBytes = 2 * 1024 * 1024, this.archiveCount = 3})
    : assert(maxFileBytes >= 1024), assert(archiveCount >= 1);

  final int maxFileBytes;
  final int archiveCount;
  Directory? _directory;
  StreamSubscription<LogRecord>? _subscription;
  Timer? _timer;
  final _clock = Stopwatch();
  int _lastBeat = 0;
  int _sequence = 0;
  int _window = -1;
  int _recordsInWindow = 0;
  int _dropped = 0;
  String? _session;
  String? _build;
  bool _healthy = false;
  Level _floor = Level.FINE;
  _Page? _lastPage;
  final Map<String, int> _servers = {};
  int? _server;
  bool? _serverHealthy;

  bool get available => _directory != null && _healthy;
  String? get directoryPath => _directory?.path;

  static const _fileName = 'journal-v1.jsonl';
  File _file(int index) => File(p.join(_directory!.path, index == 0 ? _fileName : 'journal-v1.$index.jsonl'));

  // Only the branded, local portable data directory. No shared fallback.
  void start(Directory directory, {String? build, bool observeRoot = true, bool heartbeat = true}) {
    if (_directory != null) return;
    try {
      directory.createSync(recursive: true);
      _directory = directory;
      _session = DateTime.now().toUtc().toIso8601String();
      if (build != null && RegExp(r'^[a-fA-F0-9]{7,40}$').hasMatch(build)) _build = build;
      _clock.start();
      _healthy = true;
      final previousUnclosed = _previousRunUnclosed();
      _separateInterruptedLine();
      _write(DiagnosticEvent.runStart, Level.INFO, _Source.boot, flush: true);
      if (previousUnclosed) {
        _write(DiagnosticEvent.previousRunUnclosed, Level.WARNING, _Source.boot, flush: true);
      }
      if (observeRoot) _subscription = Logger.root.onRecord.listen(recordLog);
      if (heartbeat) {
        _timer = Timer.periodic(const Duration(seconds: 5), (_) {
          final now = _clock.elapsedMilliseconds;
          final gap = now - _lastBeat;
          _lastBeat = now;
          if (gap > 8000) {
            _write(DiagnosticEvent.uiStallRecovered, Level.WARNING, _Source.ui, value: gap, flush: true);
          }
          _write(DiagnosticEvent.heartbeat, Level.INFO, _Source.ui, value: gap, flush: true);
        });
      }
    } catch (_) {
      _healthy = false;
    }
  }

  // Read only a bounded tail, not the entire previous run. A missing exit
  // marker is evidence of an unclosed session, not proof of a crash or a hang.
  bool _previousRunUnclosed() {
    try {
      final file = _file(0);
      if (!file.existsSync() || file.lengthSync() == 0) return false;
      final reader = file.openSync();
      final length = reader.lengthSync();
      final start = length > 16384 ? length - 16384 : 0;
      List<int> bytes;
      try {
        reader.setPositionSync(start);
        bytes = reader.readSync(length - start);
      } finally {
        reader.closeSync();
      }
      final lines = const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true));
      String? previousSession;
      for (final line in lines.reversed) {
        try {
          final data = jsonDecode(line);
          if (data is! Map || data['schema'] != 1 || data['session'] is! String) continue;
          previousSession ??= data['session'] as String;
          if (data['session'] != previousSession) break;
          if (data['event'] == DiagnosticEvent.runExitReady.name) return false;
        } catch (_) {
          // A forced termination can leave an incomplete final JSON line.
        }
      }
      return previousSession != null;
    } catch (_) {
      return false;
    }
  }

  void _separateInterruptedLine() {
    final file = _file(0);
    if (!file.existsSync() || file.lengthSync() == 0) return;
    final reader = file.openSync();
    int last;
    try {
      reader.setPositionSync(reader.lengthSync() - 1);
      last = reader.readByteSync();
    } finally {
      reader.closeSync();
    }
    if (last != 10) file.writeAsStringSync('\n', mode: FileMode.append, flush: true);
  }

  void setLevel(Level level) => _floor = level;

  void event(DiagnosticEvent event, {int? value, int? detail, bool? flag}) {
    _write(event, Level.INFO, _Source.ui, value: value, detail: detail, flag: flag, flush: true);
  }

  void navigation(String location) {
    if (_directory == null) return;
    final page = location.startsWith('/settings/routing-options') ? _Page.routing
      : location.startsWith('/settings') ? _Page.settings
      : location.startsWith('/home') ? _Page.home
      : location.startsWith('/profiles') ? _Page.profiles
      : location.startsWith('/logs') ? _Page.logs
      : location.startsWith('/about') ? _Page.about
      : location.startsWith('/intro') ? _Page.intro : _Page.unknown;
    if (_lastPage == page) return;
    _lastPage = page;
    event(DiagnosticEvent.navigation, value: page.index);
  }

  // Tags exist only in memory. IDs are session-local; a switch alone does not
  // prove why the engine changed its selected server.
  void observeOutbound(String tag, int delay, bool healthy) {
    if (_directory == null) return;
    final id = tag.isEmpty ? 0 : _servers[tag] ?? (_servers.length < 256
      ? _servers.putIfAbsent(tag, () => _servers.length + 1) : 0);
    if (_server != id) {
      event(DiagnosticEvent.serverChanged, value: id, detail: _server ?? 0, flag: _serverHealthy);
      _server = id;
    }
    if (_serverHealthy != healthy) {
      event(DiagnosticEvent.serverHealthChanged, value: id, detail: delay, flag: healthy);
      _serverHealthy = healthy;
    }
  }

  static const _phases = [
    'directories', 'app info', 'preferences', 'analytics', 'preferences migration',
    'window controller', 'auto start service', 'logging', 'translations', 'database',
    'profile repository', 'active profile', 'chain profile extra security',
    'chain profile unblocker', 'hiddify-core', 'restore previous connection',
    'android display mode'
  ];

  static final _connectionId = RegExp(r'\[(\d{1,10})\s+\d+(?:\.\d+)?(?:ms|s|µs|ns)\]');
  static final _ruleIndex = RegExp(r'\brouter:\s+match\[(\d{1,6})\]');
  static final _direct = RegExp(r'\boutbound/direct\[|=>\s*route\(direct\)');
  static final _wireguard = RegExp(r'\b(?:outbound|endpoint)/wireguard\[');
  static final _other = RegExp(r'\boutbound/(?:selector|urltest|vless|vmess|trojan|shadowsocks|socks|http)\[');
  static final _timing = RegExp(r'initialized in (\d{1,9})ms');

  static const _errorTypes = [
    'TimeoutException', 'FileSystemException', 'StateError', 'FormatException',
    'ArgumentError', 'RangeError', 'UnsupportedError', 'TypeError', 'FlutterError',
    'GrpcError', 'SocketException', 'HandshakeException'
  ];
  static const _sourceFiles = [
    'bootstrap.dart', 'routing_options_page.dart', 'rules_notifier.dart',
    'connection_notifier.dart', 'hiddify_core_service.dart', 'active_proxy_notifier.dart',
    'routing_config_notifier.dart', 'window_notifier.dart', 'config_option_repository.dart',
    'profile_repository.dart', 'profile_parser.dart', 'app.dart'
  ];
  static final _frame = RegExp(r'package:hiddify/[a-zA-Z0-9_/]+/([a-zA-Z0-9_]+\.dart):(\d{1,7}):\d+');

  void recordLog(LogRecord record) {
    if (_directory == null) return;
    if (!record.loggerName.startsWith('boot.') && record.level < _floor && record.level < Level.WARNING) return;
    final name = record.loggerName;
    final source = name.startsWith('boot.') ? _Source.boot
      : name == 'core.core' ? _Source.core
      : name == 'core.service' ? _Source.service
      : name == 'core.config' ? _Source.config
      : name.contains('ConnectionNotifier') ? _Source.connection
      : name.startsWith('core.') ? _Source.core
      : name.startsWith('app.') || name.startsWith('infra.') ? _Source.app : _Source.other;
    // Scan a bounded prefix. Do not retain free-form text or error objects.
    final raw = record.message.length > 4096 ? record.message.substring(0, 4096) : record.message;
    final lower = raw.toLowerCase();
    final severe = record.level >= Level.SEVERE;
    if (source == _Source.boot) {
      for (var i = 0; i < _phases.length; i++) {
        final phase = _phases[i];
        if (raw == 'initializing [$phase]') {
          _write(DiagnosticEvent.bootstrapBegin, record.level, source, value: i, flush: true);
          return;
        }
        if (raw.startsWith('[$phase] initialized in ')) {
          _write(DiagnosticEvent.bootstrapEnd, record.level, source, value: i,
            detail: int.tryParse(_timing.firstMatch(raw)?.group(1) ?? ''), flush: true);
          return;
        }
        if (raw == '[$phase] error initializing') {
          _write(DiagnosticEvent.bootstrapError, record.level, source, value: i, flush: true);
          return;
        }
      }
    }
    final cause = lower.contains('timeout') || lower.contains('timed out') ? _Cause.timeout
      : lower.contains('permission') || lower.contains('access denied') ? _Cause.permission
      : lower.contains('dns') ? _Cause.dns
      : lower.contains('wireguard') ? _Cause.wireguard
      : lower.contains('router:') ? _Cause.rule
      : lower.contains('health') || lower.contains('urltest') ? _Cause.health
      : lower.contains('connect') ? _Cause.connection : _Cause.unknown;
    final action = switch (lower) {
      'starting' => _Action.start, 'stopping' => _Action.stop,
      'restarting' => _Action.restart, 'hot reloading' => _Action.reload,
      'selecting outbound' => _Action.select,
      'hiddify-core setup done' => _Action.setup,
      _ when lower.startsWith('active proxy stream ended') => _Action.streamEnded,
      _ when lower.startsWith('error connecting, will retry') => _Action.retry,
      _ when lower.startsWith('active profile changed, reconnecting') => _Action.connect,
      _ when lower.startsWith('no active profile, disconnecting') => _Action.disconnect,
      _ => _Action.unknown,
    };
    if (source == _Source.core || source == _Source.service || source == _Source.config) {
      final outbound = _direct.hasMatch(lower) ? _Outbound.direct
        : _wireguard.hasMatch(lower) ? _Outbound.wireguard
        : _other.hasMatch(lower) ? _Outbound.other : _Outbound.unknown;
      final rule = int.tryParse(_ruleIndex.firstMatch(lower)?.group(1) ?? '');
      final match = rule == null ? _Match.unknown
        : lower.contains('process_name') || lower.contains('process_path') ? _Match.process
        : lower.contains('domain') ? _Match.domain
        : lower.contains('ip_cidr') ? _Match.ip
        : lower.contains('rule_set') ? _Match.ruleSet
        : lower.contains('protocol') ? _Match.protocol
        : lower.contains('network') ? _Match.network : _Match.unknown;
      _write(DiagnosticEvent.engineEvent, record.level, source,
        cause: cause, outbound: outbound, match: match, rule: rule, action: action,
        connection: int.tryParse(_connectionId.firstMatch(raw)?.group(1) ?? ''), flush: severe);
    } else {
      final errorType = severe ? _errorTypes.indexOf(record.error?.runtimeType.toString() ?? '') : -1;
      int? fileIndex;
      int? lineNumber;
      if (severe && record.stackTrace != null) {
        for (final frame in _frame.allMatches(record.stackTrace.toString())) {
          final index = _sourceFiles.indexOf(frame.group(1) ?? '');
          if (index < 0) continue;
          fileIndex = index;
          lineNumber = int.tryParse(frame.group(2) ?? '');
          break;
        }
      }
      _write(severe ? DiagnosticEvent.applicationError : DiagnosticEvent.applicationEvent,
        record.level, source, cause: cause, action: action, flush: severe,
        value: severe ? errorType : null, detail: fileIndex, rule: lineNumber);
    }
  }

  void _write(DiagnosticEvent event, Level level, _Source source, {
    int? value, int? detail, bool? flag, int? rule, int? connection,
    _Cause? cause, _Outbound? outbound, _Match? match, _Action? action, bool flush = false,
  }) {
    if (_directory == null) return;
    // Bound a logging storm independently of rotation. UI checkpoints and
    // heartbeat bypass the ordinary quota; a severe-error storm is also capped.
    final window = _clock.elapsedMilliseconds ~/ 1000;
    if (window != _window) {
      _window = window;
      _recordsInWindow = 0;
      if (_dropped > 0) {
        final dropped = _dropped;
        _dropped = 0;
        _write(DiagnosticEvent.suppressedRecords, Level.WARNING, _Source.app, value: dropped, flush: true);
      }
    }
    final ordinary = event == DiagnosticEvent.engineEvent ||
      event == DiagnosticEvent.applicationEvent || event == DiagnosticEvent.applicationError;
    if (ordinary && ++_recordsInWindow > 50) {
      _dropped++;
      return;
    }
    try {
      final line = jsonEncode({
        'schema': 1, 'utc': DateTime.now().toUtc().toIso8601String(),
        'session': _session, 'seq': ++_sequence, 'elapsedMs': _clock.elapsedMilliseconds,
        if (_build != null) 'build': _build,
        'level': level >= Level.SEVERE ? 'ERROR' : level >= Level.WARNING ? 'WARN'
          : level >= Level.INFO ? 'INFO' : level >= Level.FINE ? 'DEBUG' : 'TRACE',
        'source': source.name, 'event': event.name,
        if (value != null) 'value': value, if (detail != null) 'detail': detail,
        if (flag != null) 'flag': flag, if (rule != null) 'rule': rule,
        if (connection != null) 'connection': connection,
        if (cause != null) 'cause': cause.name, if (outbound != null) 'outbound': outbound.name,
        if (match != null) 'match': match.name, if (action != null) 'action': action.name,
      });
      final file = _file(0);
      final size = utf8.encode(line).length + 1;
      if (file.existsSync() && file.lengthSync() + size > maxFileBytes) {
        final oldest = _file(archiveCount);
        if (oldest.existsSync()) oldest.deleteSync();
        for (var i = archiveCount - 1; i >= 0; i--) {
          final from = _file(i);
          if (from.existsSync()) from.renameSync(_file(i + 1).path);
        }
      }
      file.writeAsStringSync('$line\n', mode: FileMode.append, flush: flush);
      _healthy = true;
    } catch (_) {
      // A diagnostic failure may not crash or reconnect the application.
      _healthy = false;
    }
  }

  // Explicit local report only. Raw core logs and native crash dumps are
  // deliberately excluded. Read a bounded snapshot of the structured journal.
  // Re-validate the schema on export. Truncated and foreign lines are not
  // copied, nor are unexpected fields. No raw core log is ever read here.
  static Map<String, dynamic>? _reportRecord(String line) {
    try {
      final raw = jsonDecode(line);
      if (raw is! Map<String, dynamic> || raw['schema'] != 1) return null;
      final data = <String, dynamic>{'schema': 1};
      for (final field in ['utc', 'session']) {
        final value = raw[field];
        if (value is! String || DateTime.tryParse(value) == null) return null;
        data[field] = DateTime.parse(value).toUtc().toIso8601String();
      }
      if (!['INFO', 'DEBUG', 'TRACE', 'WARN', 'ERROR'].contains(raw['level'])) return null;
      if (!_Source.values.any((e) => e.name == raw['source'])) return null;
      if (!DiagnosticEvent.values.any((e) => e.name == raw['event'])) return null;
      for (final field in ['level', 'source', 'event']) {
        data[field] = raw[field];
      }
      for (final field in ['seq', 'elapsedMs', 'value', 'detail', 'rule', 'connection']) {
        if (raw[field] is int) data[field] = raw[field];
      }
      if (raw['flag'] is bool) data['flag'] = raw['flag'];
      final build = raw['build'];
      if (build is String && RegExp(r'^[a-fA-F0-9]{7,40}
    if (_directory == null) throw StateError('Diagnostic journal unavailable');
    event(DiagnosticEvent.reportRequested);
    final output = StringBuffer();
    for (var i = archiveCount; i >= 0; i--) {
      final file = _file(i);
      if (!file.existsSync()) continue;
      if (file.lengthSync() > maxFileBytes) continue;
      for (final line in const LineSplitter().convert(utf8.decode(file.readAsBytesSync(), allowMalformed: true))) {
        final record = _reportRecord(line);
        if (record != null) output.writeln(jsonEncode(record));
      }
    }
    if (output.isEmpty) throw StateError('No diagnostic records');
    final report = File(p.join(_directory!.path, 'local-report.jsonl'));
    await report.writeAsString(output.toString(), flush: true);
    return report;
  }

  Future<void> close() async {
    _timer?.cancel();
    await _subscription?.cancel();
    _directory = null;
    _healthy = false;
    _clock.stop();
  }
}
).hasMatch(build)) data['build'] = build;
      if (_Cause.values.any((e) => e.name == raw['cause'])) data['cause'] = raw['cause'];
      if (_Outbound.values.any((e) => e.name == raw['outbound'])) data['outbound'] = raw['outbound'];
      if (_Match.values.any((e) => e.name == raw['match'])) data['match'] = raw['match'];
      if (_Action.values.any((e) => e.name == raw['action'])) data['action'] = raw['action'];
      return data;
    } catch (_) {
      return null;
    }
  }

  Future<File> exportReport() async {
    if (_directory == null) throw StateError('Diagnostic journal unavailable');
    event(DiagnosticEvent.reportRequested);
    final output = StringBuffer();
    for (var i = archiveCount; i >= 0; i--) {
      final file = _file(i);
      if (!file.existsSync()) continue;
      if (file.lengthSync() > maxFileBytes) continue;
      for (final line in const LineSplitter().convert(utf8.decode(file.readAsBytesSync(), allowMalformed: true))) {
        final record = _reportRecord(line);
        if (record != null) output.writeln(jsonEncode(record));
      }
    }
    if (output.isEmpty) throw StateError('No diagnostic records');
    final report = File(p.join(_directory!.path, 'local-report.jsonl'));
    await report.writeAsString(output.toString(), flush: true);
    return report;
  }

  Future<void> close() async {
    _timer?.cancel();
    await _subscription?.cancel();
    _directory = null;
    _healthy = false;
    _clock.stop();
  }
}
