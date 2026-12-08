import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/smartsuite_theme.dart';
import 'package:hiddify/features/home/widget/connection_button.dart';
import 'package:hiddify/features/home/widget/local_proxy_hint.dart';
import 'package:hiddify/features/home/widget/quick_rule_dialog.dart';
import 'package:hiddify/features/home/widget/smart_diagnostic_page.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/widget/profile_tile.dart';
import 'package:hiddify/features/proxy/active/active_proxy_card.dart';
import 'package:hiddify/features/proxy/active/active_proxy_delay_indicator.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';

enum SmartView { compact, workbench, control }

class SmartSplitHome extends ConsumerStatefulWidget {
  const SmartSplitHome({super.key});
  @override
  ConsumerState<SmartSplitHome> createState() => _SmartSplitHomeState();
}

class _SmartSplitHomeState extends ConsumerState<SmartSplitHome> {
  SmartView _view = SmartView.workbench;
  String _query = '';
  void _diagnostic() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SmartDiagnosticPage()));
  void _routing() => context.pushNamed('routingOptions');

  Widget _panel(String title, List<Widget> children) => Card(child: Padding(
    padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)), const SizedBox(height: 10), ...children],
    ),
  ));
  Widget _action(IconData icon, String label, VoidCallback callback) =>
    OutlinedButton.icon(onPressed: callback, icon: Icon(icon), label: Text(label));

  String _ruleLabel(Rule rule) {
    final builtin = BuiltinRule.of(rule);
    if (builtin != null) return builtin.present(ref.read(translationsProvider).requireValue, ref.read(ConfigOptions.region));
    return rule.name.isEmpty ? 'Правило ${rule.listOrder + 1}' : rule.name;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = ref.watch(smartAppearanceProvider);
    final palette = theme.brightness == Brightness.dark ? a.dark : a.light;
    final rulesAsync = ref.watch(rulesNotifierProvider.select((value) => value));
    final profile = ref.watch(activeProfileProvider).valueOrNull;
    final enabled = rulesAsync.where((r) => r.enabled).toList();
    final vpn = enabled.where((r) => r.outbound == Outbound.proxy).length;
    final direct = enabled.where((r) => r.outbound == Outbound.direct).length;
    final lan = enabled.any((r) => BuiltinRule.of(r) == BuiltinRule.bypassLan);
    final query = _query.trim().toLowerCase();
    final visible = rulesAsync.where((r) => query.isEmpty || _ruleLabel(r).toLowerCase().contains(query) ||
      [...r.domains, ...r.domainSuffixes, ...r.processNames, ...r.processPaths, ...r.ipCidrs].any((s) => s.toLowerCase().contains(query))).toList();
    final connection = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (profile != null) ...[ProfileTile(profile: profile, isMain: true, margin: EdgeInsets.zero), const SizedBox(height: 8)],
      const ConnectionButton(), const SizedBox(height: 8), const ActiveProxyFooter(),
      const ActiveProxyDelayIndicator(), const LocalProxyHint(),
    ]);
    final summary = _panel('Маршрутизация', [
      Wrap(spacing: 16, runSpacing: 8, children: [
        Text('VPN: $vpn'), Text('Напрямую: $direct'),
        Text(lan ? 'LAN: напрямую' : 'LAN: обход выключен', style: TextStyle(color: lan ? palette.ok : palette.warn)),
      ]),
      const SizedBox(height: 8),
      _action(Icons.rule, 'Правила и исключения', _routing),
    ]);
    final rulePanel = _panel('Правила маршрутизации', [
      Wrap(spacing: 8, runSpacing: 8, children: [
        _action(Icons.add, 'Добавить сайт', () => showQuickRule(context, application: false)),
        _action(Icons.apps, 'Добавить приложение', () => showQuickRule(context, application: true)),
      ]),
      const SizedBox(height: 10),
      TextField(onChanged: (v) => setState(() => _query = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Поиск правил')),
      const SizedBox(height: 8),
      if (visible.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Нет подходящих правил')),
      for (final r in visible.take(12))
        Column(children: [
          ListTile(dense: true, contentPadding: EdgeInsets.zero,
            leading: Icon(r.processNames.isNotEmpty || r.processPaths.isNotEmpty ? Icons.apps : Icons.language, size: 20),
            title: Text(_ruleLabel(r), maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(r.enabled ? 'Включено' : 'Выключено'),
            trailing: Text(r.outbound == Outbound.proxy ? 'VPN' : r.outbound == Outbound.direct ? 'Напрямую' : r.outbound.name,
              style: TextStyle(color: r.outbound == Outbound.proxy ? palette.accentText : palette.muted)),
            onTap: _routing),
          const Divider(height: 1),
        ]),
      TextButton(onPressed: _routing, child: Text('Все правила (${rulesAsync.length})')),
    ]);
    final diagnostics = _panel('Диагностика', [
      const Text('Проверка фактического маршрута сайта или приложения.'),
      const SizedBox(height: 8),
      _action(Icons.monitor_heart_outlined, 'Открыть диагностику', _diagnostic),
      TextButton(onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showQuickSettings(), child: const Text('Быстрые настройки')),
    ]);
    return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1250), child:
      ListView(padding: const EdgeInsets.all(16), children: [
        Text('SmartSplitVPN', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        const Text('Выборочная маршрутизация'),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final v in SmartView.values)
            ChoiceChip(label: Text(switch(v) { SmartView.compact => 'Компактный', SmartView.workbench => 'Рабочая область', SmartView.control => 'Центр управления' }),
              selected: _view == v, onSelected: (_) => setState(() => _view = v)),
        ]),
        const SizedBox(height: 12),
        if (_view == SmartView.compact)
          Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [connection, const SizedBox(height: 8), summary,
              const SizedBox(height: 8), FilledButton(onPressed: () => setState(() => _view = SmartView.workbench), child: const Text('Открыть рабочую область'))]))),
        if (_view == SmartView.workbench) ...[
          connection, const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) => constraints.maxWidth < 760
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [summary, const SizedBox(height: 8), rulePanel, const SizedBox(height: 8), diagnostics])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: rulePanel), const SizedBox(width: 12), Expanded(flex: 2, child: Column(children: [summary, const SizedBox(height: 12), diagnostics]))])),
        ],
        if (_view == SmartView.control) ...[
          diagnostics, const SizedBox(height: 8), summary, const SizedBox(height: 8),
          _panel('Управление', [
            _action(Icons.power_settings_new, 'Подключение', () => setState(() => _view = SmartView.compact)),
            const SizedBox(height: 8),
            _action(Icons.palette_outlined, 'Оформление', () => showSmartAppearance(context)),
            const SizedBox(height: 8),
            _action(Icons.settings_outlined, 'Настройки', () => ref.read(bottomSheetsNotifierProvider.notifier).showQuickSettings()),
          ]),
        ],
        const SizedBox(height: 12),
        Text('Активных правил: ${enabled.length}', style: theme.textTheme.bodySmall),
      ]),
    ));
  }
}
