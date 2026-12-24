import 'dart:math' as math;

import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/data/categories/category_definition.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/ai_wallpaper/views/ai_wallpaper_helpers.dart';
import 'package:Prism/features/prism_feed/data/wall_search_terms.dart';
import 'package:Prism/l10n/l10n.dart';

/// Category names with a translation that are not in [prismClassifierCategories].
const List<String> _moreCategories = <String>[
  'Aesthetic', 'Forest', 'Vehicles', 'Animals', 'Fantasy', 'Scenery', 'Aerial', 'Artistic', 'Clouds', 'Textures', //
  'City', 'Birds', 'Warriors', 'Illustration', 'Portraits', 'Under the Sea', 'Quotes', 'Robots', 'Spiritual',
  'Fashion', 'Kawaii', 'Sports', 'Comic', 'Tech', 'Desktop', 'Food', 'Music',
];

const int _longestPhrase = 4;

const Map<String, String> _plainLetters = <String, String>{
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'é': 'e', 'ê': 'e', 'è': 'e', 'í': 'i', 'ó': 'o', 'ô': 'o', //
  'õ': 'o', 'ö': 'o', 'ú': 'u', 'ü': 'u', 'ç': 'c', 'ñ': 'n', 'ß': 'ss',
};

final RegExp _accentedLetter = RegExp('[${_plainLetters.keys.join()}]');

bool searchesInEnglish(AppLocalizations l10n) => l10n.localeName.startsWith('en');

/// [query] with the category, colour and style words of the app language in English, because the walls are tagged in
/// English. Unknown words stay as they are.
String englishSearchQuery(String query, AppLocalizations l10n) {
  if (searchesInEnglish(l10n)) return query;
  final Map<String, String> english = _englishNames(l10n);
  final List<String> words = _words(query);
  final List<String> translated = <String>[];
  bool changed = false;
  int start = 0;
  while (start < words.length) {
    int end = math.min(words.length, start + _longestPhrase);
    String? name;
    while (end > start && (name = _lookUp(english, _fold(words.sublist(start, end).join(' ')))) == null) {
      end--;
    }
    translated.add(name ?? words[start]);
    changed = changed || name != null;
    start = name == null ? start + 1 : end;
  }
  return changed ? translated.join(' ') : query;
}

Map<String, String> _englishNames(AppLocalizations l10n) {
  final Map<String, String> exact = <String, String>{};
  final Map<String, String> singular = <String, String>{};
  void add(String label, String name) {
    final String key = _fold(_words(label).join(' '));
    exact.putIfAbsent(key, () => name);
    for (final String form in _singularForms(key)) {
      singular.putIfAbsent(form, () => name);
    }
  }

  for (final String name in <String>[...prismClassifierCategories, ..._moreCategories]) {
    add(categoryDisplayName(name, l10n), name);
  }
  for (final PrismPaletteColor color in prismPalette) {
    add(prismPaletteColorDisplayName(color, l10n), color.name);
  }
  for (final AiStylePreset style in AiStylePreset.values) {
    add(aiStyleLabel(l10n, style), style.label);
  }
  return <String, String>{...singular, ...exact};
}

String? _lookUp(Map<String, String> english, String phrase) {
  for (final String form in <String>[phrase, ..._singularForms(phrase)]) {
    if (english[form] case final String name) return name;
  }
  return null;
}

List<String> _words(String text) => <String>[
  for (final String word in text.split(searchWordSeparators))
    if (word.isNotEmpty) word,
];

String _fold(String text) => text.toLowerCase().replaceAllMapped(_accentedLetter, (match) => _plainLetters[match[0]]!);

/// Spanish and Portuguese plurals: `bosques` gives `bosque`, and `flores` gives `flor`.
List<String> _singularForms(String word) => <String>[
  if (word.length > 4 && word.endsWith('s')) word.substring(0, word.length - 1),
  if (word.length > 4 && word.endsWith('es')) word.substring(0, word.length - 2),
];
