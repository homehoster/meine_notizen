// Generiert von apply_fix_v2.dart – nicht von Hand bearbeiten.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

const _dir = 'asset/locales/';

/// Angebotene Sprachen: nur übersetzte. Die Systemsprache wird zusätzlich angeboten.
const supportedLocales = <String>[
  'bg',
  'cs',
  'da',
  'de',
  'el',
  'en',
  'es',
  'et',
  'fi',
  'fr',
  'ga',
  'hr',
  'hu',
  'it',
  'lt',
  'lv',
  'mt',
  'nl',
  'pl',
  'pt',
  'ro',
  'sk',
  'sl',
  'sv',
];

const _nativeNames = <String, String>{
  'bg': 'Български',
  'cs': 'Čeština',
  'da': 'Dansk',
  'de': 'Deutsch',
  'el': 'Ελληνικά',
  'en': 'English',
  'es': 'Español',
  'et': 'Eesti',
  'fi': 'Suomi',
  'fr': 'Français',
  'ga': 'Gaeilge',
  'hr': 'Hrvatski',
  'hu': 'Magyar',
  'it': 'Italiano',
  'lt': 'Lietuvių',
  'lv': 'Latviešu',
  'mt': 'Malti',
  'nl': 'Nederlands',
  'pl': 'Polski',
  'pt': 'Português',
  'ro': 'Română',
  'sk': 'Slovenčina',
  'sl': 'Slovenščina',
  'sv': 'Svenska',
};

/// Lädt Sprachdateien aus asset/locales. Fehlende oder leere Einträge fallen
/// auf Englisch zurück, danach auf den Schlüssel selbst.
class Locales {
  static Map<String, String> _fallback = const {};
  static Map<String, String> _current = const {};
  static String _active = 'en';
  static List<String> _available = const ['en'];

  static String get active => _active;
  static List<String> get available => _available;

  static String nativeName(String code) => _nativeNames[code] ?? code;

  /// [selection] ist 'system' (Standard) oder ein Sprachcode wie 'de'.
  static Future<void> load(String selection) async {
    _available = await _discover();
    if (_fallback.isEmpty) _fallback = await _read('en');
    _active = resolve(selection);
    _current = _active == 'en' ? _fallback : await _read(_active);
  }

  static String resolve(String selection) {
    final lower = {for (final c in _available) c.toLowerCase(): c};
    if (selection != 'system') {
      final hit = lower[selection.toLowerCase()];
      if (hit != null) return hit;
    }
    final locale = ui.PlatformDispatcher.instance.locale;
    final lang = locale.languageCode.toLowerCase();
    final script = locale.scriptCode;
    final country = locale.countryCode;
    final candidates = <String>[
      if (lang == 'zh') 'zh-hans',
      if (script != null) '$lang-${script.toLowerCase()}',
      if (country != null) '$lang-${country.toLowerCase()}',
      lang,
    ];
    for (final candidate in candidates) {
      final hit = lower[candidate];
      if (hit != null) return hit;
    }
    for (final entry in lower.entries) {
      if (entry.key.split('-').first == lang) return entry.value;
    }
    return 'en';
  }

  static Future<List<String>> _discover() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest
          .listAssets()
          .where((a) => a.startsWith(_dir) && a.endsWith('.json'))
          .map((a) => a.substring(_dir.length, a.length - '.json'.length))
          .toSet();
      final list = supportedLocales.where(assets.contains).toList()
        ..sort((a, b) => nativeName(a).compareTo(nativeName(b)));
      return list.isEmpty ? const ['en'] : list;
    } catch (_) {
      return const ['en'];
    }
  }

  static Future<Map<String, String>> _read(String code) async {
    try {
      final raw = await rootBundle.loadString('$_dir$code.json');
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final entry in json.entries)
          if (!entry.key.startsWith('@') &&
              entry.value is String &&
              (entry.value as String).isNotEmpty)
            entry.key: entry.value as String,
      };
    } catch (_) {
      return const {};
    }
  }
}

/// Übersetzt [key]; Platzhalter {name} werden aus [params] ersetzt.
String tr(String key, [Map<String, String>? params]) {
  var value = Locales._current[key] ?? Locales._fallback[key] ?? key;
  if (params != null) {
    params.forEach((name, replacement) {
      value = value.replaceAll('{$name}', replacement);
    });
  }
  return value;
}
