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
  LocalConnectionReader(this.port, {String? secret}) : _secret = secret;
  final String? _secret;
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
      if (_secret != null && _secret.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ' + _secret);
      }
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

  Future<List<DiagnosticObservation>> sample(String target, bool includeSubdomains, {bool application = false}) async {
    final host = application ? normalizeQuickExe(target) : normalizeQuickHost(target);
    final proxies = await _get('/proxies').timeout(const Duration(seconds: 4));
    final connections = await _get('/connections').timeout(const Duration(seconds: 4));
    return classifyConnections(host, includeSubdomains, proxies, connections, application: application);
  }
}

/// A selector alone is not evidence of VPN. Filter by user-selected host before returning.
List<DiagnosticObservation> classifyConnections(
  String target, bool includeSubdomains, Map<String, dynamic> proxyData,
  Map<String, dynamic> connectionData, {bool application = false}
) {
  final proxyMap = proxyData['proxies'];
  final connections = connectionData['connections'];
  if (proxyMap is! Map || connections is! List) return [];
  final result = <DiagnosticObservation>[];
  for (final row in connections.take(1000)) {
    if (row is! Map || row['metadata'] is! Map || row['chains'] is! List) continue;
    final metadata = row['metadata'] as Map;
    if (application) {
      final path = metadata['processPath'];
      if (path is! String || path.replaceAll('/', r'\').toLowerCase() != target.toLowerCase()) continue;
    }
    final raw = metadata['host'];
    if (raw is! String || raw.length > 253) continue;
    String host;
    try {
      host = normalizeQuickHost(raw);
    } on QuickRuleError {
      continue;
    }
    if (!application && host != target && !(includeSubdomains && quickSuffixMatches(host, target))) continue;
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

/// Read only the pinned Windows admin service's own current runtime config.
/// The existing OS permissions are honored. Never read its control secret,
/// search other folders, log the config or expose its API token to the UI.
Future<String> readLocalApiSecret(int port) async {
  if (!Platform.isWindows || port < 1 || port > 65535) {
    throw const FormatException('unsupported local API');
  }
  final root = Platform.environment['PROGRAMDATA'];
  if (root == null || root.isEmpty) throw const FormatException('runtime directory unavailable');
  final file = File(root + r'\Hiddify\AdminBgService\core\work\data\current-config.json');
  if (await file.length() > 2 * 1024 * 1024) throw const FormatException('runtime config too large');
  final bytes = <int>[];
  await for (final chunk in file.openRead()) {
    if (bytes.length + chunk.length > 2 * 1024 * 1024) throw const FormatException('runtime config limit');
    bytes.addAll(chunk);
  }
  return extractLocalApiSecret(jsonDecode(utf8.decode(bytes)), port);
}

/// The secret is accepted only for the exact loopback controller being queried.
String extractLocalApiSecret(Object? config, int port) {
  if (config is! Map || config['experimental'] is! Map) {
    throw const FormatException('missing local API');
  }
  final api = (config['experimental'] as Map)['clash_api'];
  if (api is! Map || api['external_controller'] != '127.0.0.1:$port') {
    throw const FormatException('unexpected local controller');
  }
  final secret = api['secret'];
  if (secret is! String || secret.isEmpty || secret.length > 512 || secret.contains(RegExp(r'[\r\n]'))) {
    throw const FormatException('local API authentication unavailable');
  }
  return secret;
}
