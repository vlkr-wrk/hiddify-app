import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

class QuickRuleError implements Exception {
  const QuickRuleError(this.message);
  final String message;
  @override
  String toString() => message;
}

String normalizeQuickHost(String input) {
  final raw = input.trim();
  if (raw.isEmpty || raw.length > 4096 || raw.contains(RegExp(r'\s'))) {
    throw const QuickRuleError('Введите один адрес сайта.');
  }
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (uri == null || !{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
      !uri.hasAuthority || uri.userInfo.isNotEmpty) {
    throw const QuickRuleError('Нужен адрес HTTP или HTTPS без данных авторизации.');
  }
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (host.length > 253 ||
      !RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(host) ||
      host.endsWith('.local') || host.endsWith('.localhost')) {
    throw const QuickRuleError('Введите доменное имя; IP и локальные адреса — в расширенных правилах.');
  }
  return host;
}

String normalizeQuickExe(String input) {
  final path = input.trim().replaceAll('/', r'\');
  if (!RegExp(r'^[a-zA-Z]:\\[^<>:"|?*\x00-\x1f]+\.exe$', caseSensitive: false).hasMatch(path) ||
      path.split(r'\').any((part) => part == '..' || part == '.')) {
    throw const QuickRuleError('Выберите локальный EXE-файл.');
  }
  return path;
}

bool quickSuffixMatches(String host, String suffix) {
  final h = host.toLowerCase();
  final s = suffix.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
  return s.isNotEmpty && (h == s || h.endsWith('.$s'));
}

bool isDirectCatchall(Rule rule) => rule.enabled &&
    rule.outbound == Outbound.direct &&
    rule.ipCidrs.contains('0.0.0.0/0') &&
    rule.ipCidrs.contains('::/0') &&
    rule.domainRegexes.contains('.+') &&
    rule.ruleSets.isEmpty && rule.processNames.isEmpty && rule.processPaths.isEmpty &&
    rule.packageNames.isEmpty && rule.portRanges.isEmpty && rule.sourcePortRanges.isEmpty &&
    rule.sourceIpCidrs.isEmpty && rule.protocols.isEmpty && rule.network == Network.all;

/// Preserve all earlier exceptions and reject overlapping explicit rules.
/// Opaque rule sets can still take priority; verify the runtime route.
List<Rule> planQuickRule(List<Rule> current, {
  required String target,
  required bool application,
  required bool includeSubdomains,
  required Outbound outbound,
}) {
  if (outbound != Outbound.proxy && outbound != Outbound.direct) {
    throw const QuickRuleError('Неподдерживаемый маршрут.');
  }
  if (current.isEmpty || !isDirectCatchall(current.last)) {
    throw const QuickRuleError('Не найдено завершающее правило Direct. Откройте расширенные правила.');
  }
  final value = application ? normalizeQuickExe(target) : normalizeQuickHost(target);
  final basename = application ? value.split(r'\').last.toLowerCase() : '';
  for (final rule in current.take(current.length - 1).where((r) => r.enabled)) {
    bool overlaps;
    if (application) {
      overlaps = rule.processPaths.any((p) => p.replaceAll('/', r'\').toLowerCase() == value.toLowerCase()) ||
          rule.processNames.any((p) => p.toLowerCase() == basename);
    } else {
      overlaps = rule.domains.any((d) => d.toLowerCase() == value ||
          (includeSubdomains && quickSuffixMatches(d, value))) ||
          rule.domainSuffixes.any((s) => quickSuffixMatches(value, s) ||
          (includeSubdomains && quickSuffixMatches(s, value))) ||
          rule.domainKeywords.any((k) => k.isNotEmpty && value.contains(k.toLowerCase()));
      for (final pattern in rule.domainRegexes) {
        try {
          if (RegExp(pattern).hasMatch(value)) overlaps = true;
        } on FormatException {
          overlaps = true;
        }
      }
    }
    if (overlaps) {
      throw const QuickRuleError('Уже есть пересекающееся правило. Проверьте его в расширенных правилах.');
    }
  }
  final result = current.map((r) => Rule.fromBuffer(r.writeToBuffer())).toList();
  final added = Rule(
    name: application ? 'Приложение: $basename' : 'Сайт: $value',
    enabled: true,
    outbound: outbound,
    network: Network.all,
    processPaths: application ? [value] : [],
    domains: !application && !includeSubdomains ? [value] : [],
    domainSuffixes: !application && includeSubdomains ? [value] : [],
  );
  final index = result.length - 1;
  // Earlier rules keep their original protobuf field presence and bytes.
  // Validate their effective order rather than silently normalizing them.
  for (var i = 0; i < current.length; i++) {
    if (current[i].listOrder != i) {
      throw const QuickRuleError('Порядок правил изменён. Проверьте расширенные правила.');
    }
  }
  added.listOrder = index;
  result.insert(index, added);
  result.last.listOrder = index + 1;
  return result;
}
