import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/data/local_connection_reader.dart';
import 'package:hiddify/features/home/model/quick_rule.dart';
import 'package:hiddify/features/home/widget/quick_rule_dialog.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SmartDiagnosticPage extends ConsumerStatefulWidget {
  const SmartDiagnosticPage({super.key});
  @override
  ConsumerState<SmartDiagnosticPage> createState() => _SmartDiagnosticPageState();
}

class _SmartDiagnosticPageState extends ConsumerState<SmartDiagnosticPage> {
  final _target = TextEditingController();
  bool _subdomains = false;
  bool _application = false;
  bool _running = false;
  bool _stop = false;
  String? _message;
  final _seen = <String, DiagnosticObservation>{};

  @override
  void dispose() {
    _stop = true;
    _target.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    try {
      final application = _application;
      final host = application ? normalizeQuickExe(_target.text) : normalizeQuickHost(_target.text);
      final port = ref.read(ConfigOptions.clashApiPort);
      final scope = _subdomains;
      setState(() { _running = true; _stop = false; _seen.clear(); _message = 'Воспроизведите проблему в выбранном ресурсе.'; });
      final secret = await readLocalApiSecret(port).timeout(const Duration(seconds: 3));
      if (!mounted || _stop) return;
      final reader = LocalConnectionReader(port, secret: secret);
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      var samples = 0;
      while (mounted && !_stop && DateTime.now().isBefore(deadline)) {
        if (ref.read(connectionNotifierProvider).asData?.value is! Connected) break;
        final rows = await reader.sample(host, scope, application: application).timeout(deadline.difference(DateTime.now()));
        if (!mounted || _stop) break;
        samples++;
        setState(() {
          for (final row in rows) {
            if (_seen.length >= 100) break;
            _seen[row.host + ':' + row.route.name] = row;
          }
        });
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      if (mounted) setState(() => _message = 'Наблюдений: ' + _seen.length.toString() + '; опросов: $samples. Отсутствие наблюдений не доказывает ошибку маршрута.');
    } on QuickRuleError catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Наблюдение завершено или локальный API недоступен. Неизвестный маршрут не подтверждён.');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = ref.watch(connectionNotifierProvider).asData?.value is Connected;
    return Scaffold(
      appBar: AppBar(title: const Text('Диагностика маршрута')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Укажите сайт или приложение, начните наблюдение и повторите проблему. Сбор только в памяти, максимум 20 секунд.'),
          DropdownButton<bool>(value: _application, isExpanded: true,
            items: const [DropdownMenuItem(value: false, child: Text('Сайт')), DropdownMenuItem(value: true, child: Text('Приложение'))],
            onChanged: _running ? null : (v) => setState(() { _application = v ?? false; _target.clear(); _seen.clear(); _message = null; })),
          const SizedBox(height: 12),
          TextField(controller: _target, enabled: !_running, decoration: InputDecoration(labelText: _application ? 'Путь к EXE' : 'Адрес сайта')),
          if (_application) TextButton.icon(icon: const Icon(Icons.folder_open), label: const Text('Выбрать EXE'),
            onPressed: _running ? null : () async {
              try {
                final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['exe']);
                final path = picked?.files.single.path;
                if (mounted && path != null) setState(() { _target.text = path; _seen.clear(); _message = null; });
              } catch (_) {
                if (mounted) setState(() => _message = 'Не удалось выбрать файл.');
              }
            }),
          if (!_application) CheckboxListTile(title: const Text('Наблюдать также поддомены'), value: _subdomains,
            onChanged: _running ? null : (v) => setState(() => _subdomains = v ?? false)),
          FilledButton(
            onPressed: _running ? () => setState(() => _stop = true) : connected ? _capture : null,
            child: Text(_running ? 'Остановить' : 'Начать диагностику'),
          ),
          if (!connected) const Text('Для наблюдения подключите VPN.'),
          if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_message!)),
          for (final row in _seen.values)
            Card(child: ListTile(
              title: Text(row.host),
              subtitle: Text(switch (row.route) {
                ObservedRoute.direct => 'Наблюдался Direct. Проверьте, должен ли ресурс идти через VPN.',
                ObservedRoute.vpn => 'Наблюдался WireGuard',
                ObservedRoute.unknown => 'Маршрут не подтверждён',
              }),
              trailing: row.route == ObservedRoute.direct ? IconButton(
                tooltip: 'Копировать домен',
                icon: const Icon(Icons.copy),
                onPressed: () => Clipboard.setData(ClipboardData(text: row.host)),
              ) : null,
              onTap: row.route == ObservedRoute.direct && !_running
                  ? () => showQuickRule(context, application: false, initial: row.host) : null,
            )),
          const SizedBox(height: 8),
          const Text('Direct не является ошибкой сам по себе. Этот экран пока не связывает DNS/TLS/HTTP-сбои с соединениями. Для сайта охват ограничен выбранным доменом, для приложения — точным путём процесса.'),
        ],
      ),
    );
  }
}
