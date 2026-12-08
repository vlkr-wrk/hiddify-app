import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/model/quick_rule.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<void> showQuickRule(BuildContext context, {required bool application, String initial = ''}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => QuickRuleDialog(application: application, initial: initial),
  );
}

class QuickRuleDialog extends ConsumerStatefulWidget {
  const QuickRuleDialog({super.key, required this.application, this.initial = ''});
  final bool application;
  final String initial;

  @override
  ConsumerState<QuickRuleDialog> createState() => _QuickRuleDialogState();
}

class _QuickRuleDialogState extends ConsumerState<QuickRuleDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  bool _subdomains = false;
  bool _vpn = true;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disconnected = ref.watch(connectionNotifierProvider).asData?.value is Disconnected;
    String? preview;
    try {
      preview = widget.application ? normalizeQuickExe(_controller.text) : normalizeQuickHost(_controller.text);
    } on QuickRuleError {
      preview = null;
    }
    return AlertDialog(
      title: Text(widget.application ? 'Добавить приложение' : 'Добавить сайт'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller, autofocus: true,
              decoration: InputDecoration(labelText: widget.application ? 'Путь к EXE' : 'Адрес сайта',
                hintText: widget.application ? r'C:\Program Files\App\App.exe' : 'Вставьте URL (Ctrl+V)'),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (widget.application)
              TextButton.icon(
                icon: const Icon(Icons.folder_open),
                label: const Text('Выбрать файл'),
                onPressed: () async {
                  try {
                    final selected = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['exe']);
                    final path = selected?.files.single.path;
                    if (mounted && path != null) setState(() { _controller.text = path; _error = null; });
                  } catch (_) {
                    if (mounted) setState(() => _error = 'Не удалось открыть список файлов.');
                  }
                },
              ),
            if (preview != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Ресурс: $preview')),
            if (!widget.application)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Включить поддомены'),
                value: _subdomains, onChanged: (v) => setState(() => _subdomains = v ?? false),
              ),
            DropdownButton<bool>(
              value: _vpn, isExpanded: true,
              items: const [
                DropdownMenuItem(value: true, child: Text('Через VPN')),
                DropdownMenuItem(value: false, child: Text('Напрямую')),
              ],
              onChanged: (v) => setState(() => _vpn = v ?? true),
            ),
            const Text('Прежние правила и исключения имеют приоритет.'),
            if (!disconnected) const Text('Сохранение в этом выпуске доступно после отключения VPN.'),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        )),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(
          onPressed: !disconnected || preview == null ? null : () {
            try {
              if (widget.application && !File(normalizeQuickExe(_controller.text)).existsSync()) {
                throw const QuickRuleError('Файл не найден.');
              }
              ref.read(rulesNotifierProvider.notifier).saveQuickRule(
                target: _controller.text, application: widget.application,
                includeSubdomains: _subdomains, outbound: _vpn ? Outbound.proxy : Outbound.direct,
              );
              Navigator.pop(context);
            } on QuickRuleError catch (e) {
              setState(() => _error = e.message);
            } catch (_) {
              setState(() => _error = 'Не удалось сохранить правило.');
            }
          },
          child: const Text('Добавить'),
        ),
      ],
    );
  }
}
