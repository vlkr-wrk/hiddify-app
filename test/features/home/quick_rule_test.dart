import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/home/model/quick_rule.dart';
import 'package:hiddify/features/home/data/local_connection_reader.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

Rule catchall() => Rule(name: 'default direct', enabled: true, outbound: Outbound.direct,
  ipCidrs: ['0.0.0.0/0','::/0'], domainRegexes: ['.+']);

void main() {
  test('URL normalization discards path, query and fragment', () {
    expect(normalizeQuickHost(' https://EXAMPLE.com/path?token=x#f '), 'example.com');
    expect(normalizeQuickHost('example.com'), 'example.com');
    for (final value in ['https://user:pass@example.com','file:///c:/test','localhost','127.0.0.1','*.example.com','x.local']) {
      expect(() => normalizeQuickHost(value), throwsA(isA<QuickRuleError>()));
    }
  });
  test('quick rule preserves previous priority and Direct catchall', () {
    final original = [Rule(name: 'LAN', enabled: true, outbound: Outbound.direct, ipCidrs: ['10.0.0.0/8']), catchall()..listOrder = 1];
    final before = RouteRule(rules: original).writeToBuffer();
    final next = planQuickRule(original, target: 'https://example.com/a', application: false, includeSubdomains: false, outbound: Outbound.proxy);
    expect(next.length, 3);
    expect(next[0].writeToBuffer(), original[0].writeToBuffer());
    expect(next[1].domains, ['example.com']);
    expect(next[1].domainSuffixes, isEmpty);
    expect(isDirectCatchall(next.last), true);
    expect(next.last.listOrder, 2);
    expect(RouteRule(rules: original).writeToBuffer(), before);
  });
  test('preserves explicit zero and nonzero order bytes in earlier rules', () {
    final original = [
      Rule(name: 'LAN', enabled: true, outbound: Outbound.direct, ipCidrs: ['10.0.0.0/8'])..listOrder = 0,
      Rule(name: 'existing', enabled: true, outbound: Outbound.proxy, domains: ['other.example.com'])..listOrder = 1,
      catchall()..listOrder = 2,
    ];
    final next = planQuickRule(original, target: 'example.com', application: false, includeSubdomains: false, outbound: Outbound.proxy);
    for (var i = 0; i < 2; i++) {
      expect(next[i].writeToBuffer(), original[i].writeToBuffer());
    }
    expect(next[2].listOrder, 2);
    expect(next[3].listOrder, 3);
    expect(original.last.listOrder, 2);
  });
  test('rejects inconsistent stored order instead of changing earlier rules', () {
    final original = [catchall()..listOrder = 2];
    expect(() => planQuickRule(original, target: 'example.com', application: false, includeSubdomains: false, outbound: Outbound.proxy), throwsA(isA<QuickRuleError>()));
  });
  test('reject overlap and missing catchall', () {
    final original = [Rule(name: 'protected', enabled: true, outbound: Outbound.direct, domainSuffixes: ['example.com']), catchall()];
    expect(() => planQuickRule(original, target: 'api.example.com', application: false, includeSubdomains: false, outbound: Outbound.proxy), throwsA(isA<QuickRuleError>()));
    expect(() => planQuickRule([], target: 'example.com', application: false, includeSubdomains: false, outbound: Outbound.proxy), throwsA(isA<QuickRuleError>()));
  });
  test('EXE uses exact local path and rejects UNC', () {
    expect(normalizeQuickExe(r'C:\Apps\Test.exe'), r'C:\Apps\Test.exe');
    expect(() => normalizeQuickExe(r'\\server\share\Test.exe'), throwsA(isA<QuickRuleError>()));
    final next = planQuickRule([catchall()], target: r'C:\Apps\Test.exe', application: true, includeSubdomains: false, outbound: Outbound.proxy);
    expect(next.first.processPaths, [r'C:\Apps\Test.exe']);
    expect(next.first.processNames, isEmpty);
  });
  test('API auth is allowed only for the selected loopback port', () {
    final config = {'experimental': {'clash_api': {'external_controller': '127.0.0.1:16756', 'secret': 'synthetic-only'}}};
    expect(extractLocalApiSecret(config, 16756), 'synthetic-only');
    expect(() => extractLocalApiSecret(config, 16757), throwsFormatException);
    expect(() => extractLocalApiSecret({'experimental': {'clash_api': {'external_controller': '0.0.0.0:16756', 'secret': 'synthetic-only'}}}, 16756), throwsFormatException);
  });
  test('application observation is limited to exact process path', () {
    final proxies = {'proxies': {'wg': {'type': 'WireGuard'}}};
    final connections = {'connections': [
      {'metadata':{'host':'example.com','processPath':r'C:\Apps\Test.exe'},'chains':['wg']},
      {'metadata':{'host':'other.example.com','processPath':r'C:\Other\Test.exe'},'chains':['wg']},
      {'metadata':{'host':'ignored.example.com'},'chains':['wg']},
    ]};
    final rows = classifyConnections(r'C:\Apps\Test.exe', false, proxies, connections, application: true);
    expect(rows.map((r) => r.host), ['example.com']);
  });
  test('diagnosis scopes hosts and does not infer a selector route', () {
    final proxies = {'proxies': {'wg': {'type': 'WireGuard'}, 'select': {'type':'Selector'}}};
    final connections = {'connections': [
      {'metadata':{'host':'api.example.com'},'chains':['wg','select']},
      {'metadata':{'host':'example.com'},'chains':['direct-hide']},
      {'metadata':{'host':'unknown.example.com'},'chains':['select']},
      {'metadata':{'host':'notexample.com'},'chains':['wg']},
    ]};
    final rows = classifyConnections('example.com', true, proxies, connections);
    expect(rows.map((r) => r.route), [ObservedRoute.vpn, ObservedRoute.direct, ObservedRoute.unknown]);
    expect(classifyConnections('example.com', false, proxies, connections).length, 1);
  });
}
