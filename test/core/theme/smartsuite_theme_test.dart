import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/smartsuite_theme.dart';
import 'package:hiddify/core/theme/theme_extensions.dart';

void main() {
  test('six palettes, exact roles and correct modes', () {
    expect(smartPalettes.length, 6);
    for (final p in smartPalettes.values) {
      expect(p.colors.length, 18);
      expect(p.theme().colorScheme.primary, p.accent);
      expect(p.theme().colorScheme.onSurface, p.fg);
      expect(p.theme().scaffoldBackgroundColor, p.bg);
    }
    expect(SmartAppearance('arctic-system', null).mode, ThemeMode.system);
    expect(SmartAppearance('graphite-system', null).dark.dark, true);
    expect(SmartAppearance('carbon-light', null).mode, ThemeMode.light);
    expect(SmartAppearance('atelier-light', null).dark.dark, false);
  });
  // Connected server card and delay indicator dereference this extension.
  test('every palette supplies connected and idle theme colors', () {
    for (final p in smartPalettes.values) {
      final extension = p.theme().extension<ConnectionButtonTheme>();
      expect(extension, isNotNull, reason: p.label);
      expect(extension!.connectedColor, p.ok);
      expect(extension.idleColor, p.muted);
    }
  });

  testWidgets('connected-state theme contract survives palette switches', (tester) async {
    for (final p in smartPalettes.values) {
      await tester.pumpWidget(MaterialApp(
        theme: p.theme(),
        home: Scaffold(body: Builder(builder: (context) {
          final connection = Theme.of(context).extension<ConnectionButtonTheme>()!;
          return Row(children: [
            Icon(Icons.check_circle, color: connection.connectedColor!),
            Text('42 ms', style: TextStyle(color: connection.connectedColor!)),
          ]);
        })),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: p.label);
      expect(find.text('42 ms'), findsOneWidget);
      expect(find.byType(ErrorWidget), findsNothing);
    }
  });

  test('override, inheritance and invalid values', () {
    expect(smartResolve('carbon-light', 'graphite-dark'), 'carbon-light');
    expect(smartResolve(null, 'graphite-dark'), 'graphite-dark');
    expect(smartResolve('carbon-dark', 'graphite-dark'), 'graphite-dark');
    expect(smartResolve(null, 'unknown'), 'arctic-system');
    expect(smartFamilyFromJson({'schemaVersion': 1, 'global': {'family':'graphite','mode':'system'}}), 'graphite-system');
    expect(smartFamilyFromJson({'schemaVersion': 1, 'global': {'family':'carbon','mode':'dark'}}), isNull);
    expect(smartFamilyFromJson({'schemaVersion': 2}), isNull);
  });
}
