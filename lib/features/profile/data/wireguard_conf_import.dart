// DEV-001: local WireGuard import, based on Hiddify's endpoint format.
// The original Hiddify license applies. Never include a field value in an error.
import 'dart:convert';
import 'dart:io';

class WireGuardImport {
  const WireGuardImport(this.json);
  final String json;
}

class WireGuardImportException implements Exception {
  const WireGuardImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

Never _invalid(String message) => throw WireGuardImportException(message);

/// Converts ordinary WireGuard configs to sing-box endpoints. Other profile
/// formats, including extended WireGuard dialects, stay on the upstream path.
/// DNS remains managed by Hiddify. No file I/O, network calls or logging here.
WireGuardImport? parseWireGuardConf(String input) {
  final lines = input.replaceFirst('\uFEFF', '').split('\n')
      .map((line) => line.split(RegExp(r'[#;]')).first.trim())
      .where((line) => line.isNotEmpty).toList();
  if (lines.isEmpty || lines.first.toLowerCase() != '[interface]') return null;
  final endpoints = <Map<String, dynamic>>[];
  Map<String, String>? interface;
  Map<String, String>? peer;
  Map<String, String>? section;
  const interfaceFields = {'privatekey', 'address', 'dns', 'mtu'};
  const peerFields = {'publickey', 'presharedkey', 'endpoint', 'allowedips', 'persistentkeepalive'};

  void finish() {
    final i = interface;
    final p = peer;
    if (i == null || p == null) _invalid('WireGuard: missing Interface or Peer section.');
    final privateKey = _key(i['privatekey']);
    final publicKey = _key(p['publickey']);
    final local = _prefixes(i['address']);
    final allowed = _prefixes(p['allowedips']);
    final endpoint = p['endpoint'] ?? '';
    final match = RegExp(r'^(\[[0-9a-fA-F:.]+\]|[a-zA-Z0-9._-]+):(\d{1,5})$').firstMatch(endpoint);
    if (match == null) _invalid('WireGuard: invalid Endpoint.');
    final host = match.group(1)!;
    final address = host.startsWith('[') ? host.substring(1, host.length - 1) : host;
    if (host.startsWith('[') && InternetAddress.tryParse(address)?.type != InternetAddressType.IPv6) {
      _invalid('WireGuard: invalid Endpoint.');
    }
    final port = _number(match.group(2)!, 1, 65535);
    final mtu = i['mtu'];
    final keepalive = p['persistentkeepalive'];
    final preshared = p['presharedkey'];
    final index = endpoints.length + 1;
    endpoints.add({
      'type': 'wireguard',
      'tag': 'WireGuard-$index',
      'system': false,
      'address': local,
      'private_key': privateKey,
      if (mtu != null) 'mtu': _number(mtu, 576, 65535),
      'peers': [
        {
          'address': address,
          'port': port,
          'public_key': publicKey,
          'allowed_ips': allowed,
          if (preshared != null) 'pre_shared_key': _key(preshared),
          if (keepalive != null) 'persistent_keepalive_interval': _number(keepalive, 0, 65535),
        },
      ],
    });
  }

  for (final line in lines) {
    final lower = line.toLowerCase();
    if (lower == '[interface]') {
      if (interface != null) finish();
      interface = <String, String>{};
      peer = null;
      section = interface;
      continue;
    }
    if (lower == '[peer]') {
      if (interface == null) _invalid('WireGuard: missing Interface section.');
      // Do not reinterpret a multi-peer interface as separate VPN servers.
      if (peer != null) return null;
      peer = <String, String>{};
      section = peer;
      continue;
    }
    final split = line.indexOf('=');
    final current = section;
    if (current == null || split <= 0) _invalid('WireGuard: invalid configuration structure.');
    final name = line.substring(0, split).trim().toLowerCase();
    final value = line.substring(split + 1).trim();
    // Preserve upstream handling of extensions rather than dropping options.
    if (!(identical(current, interface) ? interfaceFields : peerFields).contains(name)) return null;
    if (value.isEmpty || current.containsKey(name)) _invalid('WireGuard: empty or duplicate field.');
    current[name] = value;
  }
  finish();
  return WireGuardImport(jsonEncode({'outbounds': <Object>[], 'endpoints': endpoints}));
}

String _key(String? value) {
  if (value == null || !RegExp(r'^[A-Za-z0-9+/]{43}=$').hasMatch(value)) {
    _invalid('WireGuard: invalid key format.');
  }
  try {
    if (base64Decode(value).length != 32) _invalid('WireGuard: invalid key length.');
  } on FormatException {
    _invalid('WireGuard: invalid key format.');
  }
  return value;
}

int _number(String value, int min, int max) {
  final parsed = int.tryParse(value);
  if (!RegExp(r'^\d+$').hasMatch(value) || parsed == null || parsed < min || parsed > max) {
    _invalid('WireGuard: invalid numeric field.');
  }
  return parsed;
}

List<String> _prefixes(String? value) {
  if (value == null) _invalid('WireGuard: missing address list.');
  return value.split(',').map((item) {
    final parts = item.trim().split('/');
    final raw = parts.first.trim();
    final ip = InternetAddress.tryParse(raw);
    if (parts.length > 2 || raw.contains('%') || ip == null) _invalid('WireGuard: invalid IP prefix.');
    final max = ip.type == InternetAddressType.IPv4 ? 32 : 128;
    final bits = parts.length == 1 ? max : _number(parts[1].trim(), 0, max);
    final address = ip.address;
    return '$address/$bits';
  }).toList();
}
