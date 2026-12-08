import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/features/home/widget/connection_button.dart';
import 'package:hiddify/features/home/widget/local_proxy_hint.dart';
import 'package:hiddify/features/home/widget/quick_rule_dialog.dart';
import 'package:hiddify/features/home/widget/smart_diagnostic_page.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/widget/profile_tile.dart';
import 'package:hiddify/features/proxy/active/active_proxy_card.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';

class SmartSplitHome extends ConsumerWidget {
  const SmartSplitHome({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(rulesNotifierProvider).where((r) => r.enabled && r.outbound == Outbound.proxy).toList();
    final domains = rules.expand((r) => [...r.domains, ...r.domainSuffixes]).toSet().length;
    final apps = rules.expand((r) => [...r.processNames, ...r.processPaths]).toSet().length;
    final profile = ref.watch(activeProfileProvider).valueOrNull;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (profile != null) ProfileTile(profile: profile, isMain: true, margin: EdgeInsets.zero),
          const ConnectionButton(),
          const ActiveProxyFooter(),
          const SizedBox(height: 12),
          Text('Выборочная маршрутизация', style: Theme.of(context).textTheme.titleLarge),
          const Text('Существующие правила и исключения сохраняются.'),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth >= 520 ? (constraints.maxWidth - 8) / 2 : constraints.maxWidth;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              SizedBox(width: width, child: Card(child: ListTile(
                leading: const Icon(Icons.language),
                title: Text('$domains доменов через VPN'),
                subtitle: const Text('Добавить сайт'),
                trailing: const Icon(Icons.add),
                onTap: () => showQuickRule(context, application: false),
              ))),
              SizedBox(width: width, child: Card(child: ListTile(
                leading: const Icon(Icons.apps),
                title: Text('$apps записей приложений'),
                subtitle: const Text('Добавить приложение'),
                trailing: const Icon(Icons.add),
                onTap: () => showQuickRule(context, application: true),
              ))),
            ]);
          }),
          Card(child: ListTile(
            leading: const Icon(Icons.monitor_heart_outlined),
            title: const Text('Что-то не работает?'),
            subtitle: const Text('Диагностика маршрута сайта'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SmartDiagnosticPage())),
          )),
          OutlinedButton.icon(
            onPressed: () => context.pushNamed('routingOptions'),
            icon: const Icon(Icons.rule),
            label: const Text('Все правила и исключения'),
          ),
          TextButton(
            onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showQuickSettings(),
            child: const Text('Быстрые настройки'),
          ),
          const LocalProxyHint(),
        ],
      ),
    ));
  }
}
