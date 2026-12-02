import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/profile/data/wireguard_conf_import.dart';

final syntheticKey = base64Encode(List<int>.filled(32, 1));
String conf({String address = '192.0.2.3', String endpoint = 'example.invalid:51820',
    String extra = ''}) => '''
[Interface]
PrivateKey = $syntheticKey
Address = $address
DNS = 192.0.2.53
$extra
[Peer]
PublicKey = $syntheticKey
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = $endpoint
PersistentKeepalive = 25
''';

void main() {
  test('normalizes missing masks, preserves explicit masks and peer options', () {
    final config = jsonDecode(parseWireGuardConf(conf(address: '192.0.2.3, 2001:db8::1, 10.0.0.2/24'))!.json);
    final ep = config['endpoints'][0];
    expect(ep['type'], 'wireguard');
    expect(ep['address'], ['192.0.2.3/32', '2001:db8::1/128', '10.0.0.2/24']);
    expect(ep['peers'][0]['port'], 51820);
    expect(ep['peers'][0]['allowed_ips'], ['0.0.0.0/0', '::/0']);
    expect(ep['peers'][0]['persistent_keepalive_interval'], 25);
    expect(config['outbounds'], isEmpty);
  });
  test('combines ordinary configs and assigns distinct endpoint tags', () {
    final config = jsonDecode(parseWireGuardConf(conf() + '\n' + conf(endpoint: '[2001:db8::2]:443'))!.json);
    expect(config['endpoints'].length, 2);
    expect(config['endpoints'][1]['tag'], 'WireGuard-2');
    expect(config['endpoints'][1]['peers'][0]['address'], '2001:db8::2');
  });
  test('invalid prefixes and endpoints fail without disclosing values', () {
    for (final input in [conf(address: '192.0.2.3/33'), conf(endpoint: 'example.invalid:0')]) {
      expect(() => parseWireGuardConf(input), throwsA(isA<WireGuardImportException>()));
    }
    expect(() => parseWireGuardConf(conf().replaceFirst(syntheticKey, 'secret-invalid')),
        throwsA(isA<WireGuardImportException>().having((e) => e.message, 'message', isNot(contains('secret-invalid')))));
  });
  test('does not rewrite unrelated or extended profiles', () {
    expect(parseWireGuardConf('{"outbounds":[]}'), isNull);
    expect(parseWireGuardConf('vless://example.invalid'), isNull);
    expect(parseWireGuardConf(conf(extra: 'Jc = 4')), isNull);
  });
}
