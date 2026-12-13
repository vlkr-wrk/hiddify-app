import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hiddify/core/theme/theme_extensions.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

// SmartSuite v1.0: exact approved semantic roles. No network or VPN side effects.
class SmartPalette {
  const SmartPalette(this.label, this.dark, this.colors);
  final String label;
  final bool dark;
  final List<Color> colors;
  Color get bg => colors[0];
  Color get panel => colors[1];
  Color get head => colors[2];
  Color get side => colors[3];
  Color get fg => colors[4];
  Color get muted => colors[5];
  Color get line => colors[6];
  Color get accent => colors[7];
  Color get on => colors[8];
  Color get accentText => colors[9];
  Color get soft => colors[10];
  Color get ok => colors[14];
  Color get okSoft => colors[15];
  Color get warn => colors[16];

  ThemeData theme() {
    final brightness = dark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness).copyWith(
      primary: accent, onPrimary: on, primaryContainer: soft, onPrimaryContainer: accentText,
      secondary: accentText, onSecondary: panel, secondaryContainer: soft, onSecondaryContainer: fg,
      surface: panel, onSurface: fg, onSurfaceVariant: muted, outline: line, outlineVariant: line,
      surfaceContainerLowest: panel, surfaceContainerLow: bg, surfaceContainer: panel,
      surfaceContainerHigh: side, surfaceContainerHighest: soft,
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(6));
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'Segoe UI',
      scaffoldBackgroundColor: bg, dividerColor: line, visualDensity: VisualDensity.compact,
      extensions: <ThemeExtension<dynamic>>[
        ConnectionButtonTheme(idleColor: muted, connectedColor: ok),
      ],
    );
    return base.copyWith(
      appBarTheme: AppBarTheme(backgroundColor: head, foregroundColor: fg, elevation: 0,
        surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
      cardTheme: CardThemeData(color: panel, elevation: 0, surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero, shape: shape.copyWith(side: BorderSide(color: line))),
      navigationRailTheme: NavigationRailThemeData(backgroundColor: side,
        indicatorColor: soft, indicatorShape: shape,
        selectedIconTheme: IconThemeData(color: accentText),
        unselectedIconTheme: IconThemeData(color: muted),
        selectedLabelTextStyle: TextStyle(color: accentText, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: TextStyle(color: fg)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: shape,
        backgroundColor: accent, foregroundColor: on, minimumSize: const Size(48, 38))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: shape,
        side: BorderSide(color: line), foregroundColor: accentText, minimumSize: const Size(48, 38))),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: shape, foregroundColor: accentText)),
      inputDecorationTheme: InputDecorationTheme(isDense: true, filled: true, fillColor: panel,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: accent, width: 2))),
      dialogTheme: DialogThemeData(backgroundColor: panel, surfaceTintColor: Colors.transparent, shape: shape),
      chipTheme: base.chipTheme.copyWith(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
    );
  }
}

const smartPalettes = <String, SmartPalette>{
  'arctic-light': SmartPalette('Arctic Steel · Светлая', false, [Color(0xFFF4F7FA), Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFFE9EFF4), Color(0xFF142D40), Color(0xFF506777), Color(0xFFCBD7E0), Color(0xFF16658D), Color(0xFFFFFFFF), Color(0xFF145E85), Color(0xFFDDECF4), Color(0xFFFFFFFF), Color(0xFFCADCE7), Color(0xFFB7D0E0), Color(0xFF176943), Color(0xFFE2F2E9), Color(0xFF8A540C), Color(0xFF16658D)]),
  'arctic-dark': SmartPalette('Arctic Steel · Тёмная', true, [Color(0xFF14202B), Color(0xFF1C2A36), Color(0xFF182631), Color(0xFF111D27), Color(0xFFE5F0F6), Color(0xFFA4B8C5), Color(0xFF344857), Color(0xFF8BD0F0), Color(0xFF112A3A), Color(0xFF9EDBF7), Color(0xFF243E50), Color(0xFF1C2D3A), Color(0xFF365267), Color(0xFF3C6479), Color(0xFF8BDBB0), Color(0xFF203D37), Color(0xFFF1C17C), Color(0xFF8BD0F0)]),
  'graphite-light': SmartPalette('Graphite Blue · Светлая', false, [Color(0xFFF1F4F8), Color(0xFFFFFFFF), Color(0xFFF9FAFC), Color(0xFFE7EDF5), Color(0xFF192B42), Color(0xFF56697E), Color(0xFFC9D3E0), Color(0xFF1766BF), Color(0xFFFFFFFF), Color(0xFF155AA9), Color(0xFFE1EDFC), Color(0xFFEFF5FF), Color(0xFFC5D8F2), Color(0xFFB4CEEF), Color(0xFF1D7048), Color(0xFFE1F2E9), Color(0xFF8F5408), Color(0xFF1766BF)]),
  'graphite-dark': SmartPalette('Graphite Blue · Тёмная', true, [Color(0xFF101722), Color(0xFF151F2D), Color(0xFF141D29), Color(0xFF101925), Color(0xFFEAF1FB), Color(0xFFA5B5C9), Color(0xFF2B3C52), Color(0xFF2874D6), Color(0xFFFFFFFF), Color(0xFF93C3FF), Color(0xFF203754), Color(0xFF192B42), Color(0xFF32517A), Color(0xFF3A5D89), Color(0xFF67D3A7), Color(0xFF203E38), Color(0xFFF2BB73), Color(0xFF2874D6)]),
  'carbon-light': SmartPalette('Carbon Teal · Светлая', false, [Color(0xFFEEF4F3), Color(0xFFFFFFFF), Color(0xFFF6FAF9), Color(0xFFE1EDE9), Color(0xFF132F2D), Color(0xFF4A6863), Color(0xFFB8CFCA), Color(0xFF00766D), Color(0xFFFFFFFF), Color(0xFF00675F), Color(0xFFD8EDE8), Color(0xFFE9F6F2), Color(0xFFA9D4C9), Color(0xFF93C7BC), Color(0xFF216C36), Color(0xFFDDF0E3), Color(0xFF8C5208), Color(0xFF00766D)]),
  'atelier-light': SmartPalette('Copper Atelier · Светлая', false, [Color(0xFFF4F0E9), Color(0xFFFFFCF7), Color(0xFFFFFCF7), Color(0xFFEDE5D9), Color(0xFF30291F), Color(0xFF6B5E4F), Color(0xFFD9CDBC), Color(0xFF9B482B), Color(0xFFFFFFFF), Color(0xFF8D3E22), Color(0xFFF3E2D6), Color(0xFFF8EDE2), Color(0xFFE3C6B3), Color(0xFFD9B69F), Color(0xFF42633D), Color(0xFFE5EDDE), Color(0xFF8C550B), Color(0xFF9B482B)]),
};

const smartChoices = <String, String>{
  'arctic-system': 'Arctic Steel · Системная',
  'arctic-light': 'Arctic Steel · Светлая',
  'arctic-dark': 'Arctic Steel · Тёмная',
  'graphite-system': 'Graphite Blue · Системная',
  'graphite-light': 'Graphite Blue · Светлая',
  'graphite-dark': 'Graphite Blue · Тёмная',
  'carbon-light': 'Carbon Teal · Светлая',
  'atelier-light': 'Copper Atelier · Светлая',
};
String? validSmartChoice(Object? value) => value is String && smartChoices.containsKey(value) ? value : null;
String smartResolve(String? individual, String? family) =>
    validSmartChoice(individual) ?? validSmartChoice(family) ?? 'arctic-system';

String? smartFamilyFromJson(Object? input) {
  if (input is! Map || input['schemaVersion'] != 1) return null;
  final global = input['global'];
  if (global is! Map || global['family'] is! String || global['mode'] is! String) return null;
  return validSmartChoice('${global['family']}-${global['mode']}');
}

class SmartAppearance {
  const SmartAppearance(this.individual, this.family);
  final String? individual;
  final String? family;
  String get choice => smartResolve(individual, family);
  ThemeMode get mode => choice.endsWith('-system') ? ThemeMode.system :
      choice.endsWith('-dark') ? ThemeMode.dark : ThemeMode.light;
  SmartPalette get light => smartPalettes[choice.replaceAll(RegExp(r'-(system|dark)$'), '-light')]!;
  SmartPalette get dark => smartPalettes[choice.replaceAll(RegExp(r'-(system|light)$'), '-dark')] ?? light;
}

final smartAppearanceProvider = StateNotifierProvider<SmartAppearanceController, SmartAppearance>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider).requireValue;
  return SmartAppearanceController(prefs);
});

class SmartAppearanceController extends StateNotifier<SmartAppearance> {
  SmartAppearanceController(this._prefs) : super(SmartAppearance(
    validSmartChoice(_prefs.getString('smart_appearance_override')),
    validSmartChoice(_prefs.getString('smart_appearance_family_cache')),
  )) {
    // Proposed read-only integration point in the existing WORKSPACE user settings directory.
    // WORKSPACE owns this file; VPN never creates or edits it.
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }
  final SharedPreferences _prefs;
  Timer? _timer;
  bool _reading = false;
  DateTime? _lastFamilyModified;
  int? _lastFamilySize;
  Future<void> _refresh() async {
    if (_reading || !mounted || !Platform.isWindows) return;
    final root = Platform.environment['LOCALAPPDATA'];
    if (root == null || root.isEmpty) return;
    _reading = true;
    try {
      final file = File(p.join(root, 'WorkspaceAI', 'appearance.json'));
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size > 65536) {
        _lastFamilyModified = null;
        _lastFamilySize = null;
        return;
      }
      if (_lastFamilyModified == stat.modified && _lastFamilySize == stat.size) return;
      final value = smartFamilyFromJson(jsonDecode(await file.readAsString()));
      if (value != null) {
        _lastFamilyModified = stat.modified;
        _lastFamilySize = stat.size;
      }
      if (!mounted || value == null || value == state.family) return;
      await _prefs.setString('smart_appearance_family_cache', value);
      if (mounted) state = SmartAppearance(state.individual, value);
    } catch (_) {
      // Retain the last valid theme; appearance must never prevent startup.
    } finally { _reading = false; }
  }
  Future<bool> setIndividual(String? value) async {
    if (value != null && validSmartChoice(value) == null) return false;
    final ok = value == null ? await _prefs.remove('smart_appearance_override') :
      await _prefs.setString('smart_appearance_override', value);
    if (ok && mounted) state = SmartAppearance(value, state.family);
    return ok;
  }
  @override
  void dispose() { _timer?.cancel(); super.dispose(); }
}

class SmartAppearanceTile extends ConsumerWidget {
  const SmartAppearanceTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(smartAppearanceProvider);
    return ListTile(
      leading: const Icon(Icons.palette_outlined),
      title: const Text('Оформление'),
      subtitle: Text('${appearance.individual == null ? 'Как в семействе' : 'Индивидуально'} · ${smartChoices[appearance.choice]}'),
      onTap: () => showSmartAppearance(context),
    );
  }
}

Future<void> showSmartAppearance(BuildContext context) => showDialog<void>(
  context: context, builder: (_) => const _SmartAppearanceDialog(),
);

class _SmartAppearanceDialog extends ConsumerStatefulWidget {
  const _SmartAppearanceDialog();
  @override
  ConsumerState<_SmartAppearanceDialog> createState() => _SmartAppearanceDialogState();
}
class _SmartAppearanceDialogState extends ConsumerState<_SmartAppearanceDialog> {
  bool _saving = false;
  Future<void> _change(String? value) async {
    setState(() => _saving = true);
    try {
      final ok = await ref.read(smartAppearanceProvider.notifier).setIndividual(value);
      if (mounted && !ok) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не удалось сохранить оформление')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не удалось сохранить оформление')));
    } finally { if (mounted) setState(() => _saving = false); }
  }
  @override
  Widget build(BuildContext context) {
    final a = ref.watch(smartAppearanceProvider);
    return AlertDialog(
      title: const Text('Оформление SmartSuite'),
      content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile(title: const Text('Как в семействе'), contentPadding: EdgeInsets.zero,
            subtitle: Text(a.family == null ? 'Общая настройка ещё недоступна. Arctic Steel · системная.' : smartChoices[a.family]!),
            value: a.individual == null, onChanged: _saving ? null : (v) => _change(v ? null : a.choice)),
          const Divider(),
          const Text('Индивидуальное оформление'),
          const SizedBox(height: 8),
          for (final entry in smartChoices.entries)
            ListTile(dense: true, contentPadding: EdgeInsets.zero, enabled: !_saving,
              leading: Container(width: 32, height: 24, decoration: BoxDecoration(
                color: smartPalettes[entry.key.replaceAll('-system','-light')]!.accent,
                borderRadius: BorderRadius.circular(6))),
              title: Text(entry.value), trailing: a.individual == entry.key ? const Icon(Icons.check) : null,
              onTap: _saving ? null : () => _change(entry.key)),
          const Text('Изменение оформления не меняет VPN, профили или маршруты.'),
        ],
      ))),
      actions: [TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Закрыть'))],
    );
  }
}
