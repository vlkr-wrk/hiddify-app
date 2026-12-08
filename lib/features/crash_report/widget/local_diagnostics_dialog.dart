import 'package:flutter/material.dart';
import 'package:hiddify/core/logger/diagnostic_journal.dart';

/// The branded build never passes its logs through the upstream report uploader.
class LocalDiagnosticsDialog extends StatefulWidget {
  const LocalDiagnosticsDialog({super.key});

  @override
  State<LocalDiagnosticsDialog> createState() => _LocalDiagnosticsDialogState();
}

class _LocalDiagnosticsDialogState extends State<LocalDiagnosticsDialog> {
  bool _busy = false;
  String? _result;

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final file = await diagnosticJournal.exportReport();
      if (mounted) setState(() => _result = 'Отчёт сохранён локально:\n${file.path}');
    } catch (_) {
      if (mounted) setState(() => _result = 'Не удалось сохранить отчёт. Проверьте доступ к папке данных.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Локальная диагностика'),
    content: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(diagnosticJournal.available ? 'Журнал работает.' : 'Запись журнала недоступна.'),
        const SizedBox(height: 8),
        const Text('Отчёт содержит структурированные события интерфейса и ядра. Сырые конфигурации, ключи и пароли не включаются. Ничего не отправляется автоматически.'),
        if (_result != null) ...[const SizedBox(height: 12), SelectableText(_result!)],
      ],
    )),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Закрыть')),
      FilledButton(onPressed: _busy ? null : _export, child: Text(_busy ? 'Сохранение…' : 'Сохранить отчёт')),
    ],
  );
}
