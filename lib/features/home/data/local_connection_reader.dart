import 'dart:convert';
import 'dart:io';
import 'package:hiddify/features/home/model/quick_rule.dart';

enum ObservedRoute { direct, vpn, unknown }

class DiagnosticObservation {
  const DiagnosticObservation(this.host, this.route);
  final String host;
  final ObservedRoute route;
}

/// Loopback only. No proxy, redirects, payload collection, disk writes or external calls.
/// A missing/unauthorized API is explicit.
class LocalConnectionReader {
  LocalConnectionReader(this.port);
  final int port;
  static const _limit = 2 * 1024 * 1024;

  Future<Map<String, dynamic>> _get(String path) async {
    if (port < 1 || port > 65535 || !{'/connections', '/proxies'}.contains(path)) {
      throw const FormatException('invalid local API');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    client.findProxy = (_) => 'DIRECT';
    try {
      final request = await client.getUrl(Uri(
        scheme: 'http', host: '127.0.0.1', port: port, path: path,
      )).timeout(const Duration(seconds: 3));
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) throw const HttpException('local API unavailable');
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 3))) {
        if (bytes.length + chunk.length > _limit) throw const FormatException('response limit');
        bytes.addAll(chunk);
      }
      final value = jsonDecode(utf8.decode(bytes));
      if (value is! Map<String, dynamic>) throw const FormatException('invalid response');
      return value;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<DiagnosticObservation>> sample(String target, bool includeSubdomains) async {
    final host = normalizeQuickHost(target);
    final proxies = await _get('/proxies').timeout(const Duration(seconds: 4));
    final connections = await _get('/connections').timeout(const Duration(seconds: 4));
    return classifyConnections(host, includeSubdomains, proxies, connections);
  }
}

/// A selector alone is not evidence of VPN. Filter by user-selected host before returning.
List<DiagnosticObservation> classifyConnections(
  String target, bool includeSubdomains, Map<String, dynamic> proxyData,
  Map<String, dynamic> connectionData,
) {
  final proxyMap = proxyData['proxies'];
  final connections = connectionData['connections'];
  if (proxyMap is! Map || connections is! List) return [];
  final result = <DiagnosticObservation>[];
  for (final row in connections.take(1000)) {
    if (row is! Map || row['metadata'] is! Map || row['chains'] is! List) continue;
    final raw = (row['metadata'] as Map)['host'];
    if (raw is! String || raw.length > 253) continue;
    String host;
    try {
      host = normalizeQuickHost(raw);
    } on QuickRuleError {
      continue;
    }
    if (host != target && !(includeSubdomains && quickSuffixMatches(host, target))) continue;
    bool direct = false;
    bool vpn = false;
    for (final tag in (row['chains'] as List).take(16)) {
      if (tag is! String) continue;
      final proxy = proxyMap[tag];
      final type = proxy is Map ? proxy['type']?.toString().toLowerCase() : null;
      if (type == 'wireguard') vpn = true;
      if (type == 'direct' || RegExp(r'^direct(?:-hide)?$', caseSensitive: false).hasMatch(tag)) direct = true;
    }
    final route = direct == vpn ? ObservedRoute.unknown : (vpn ? ObservedRoute.vpn : ObservedRoute.direct);
    result.add(DiagnosticObservation(host, route));
    if (result.length >= 100) break;
  }
  return result;
}
