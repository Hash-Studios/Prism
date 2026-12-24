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
  '\u0958': 'क', '\u0959': 'ख', '\u095A': 'ग', '\u095B': 'ज', '\u095C': 'ड', '\u095D': 'ढ', '\u095E': 'फ',
  '\u095F': 'य',
};

final RegExp _accentedLetter = RegExp('[${_plainLetters.keys.join()}]');
final RegExp _combiningMarks = RegExp(r'[\u0300-\u036F\u093C]');
final RegExp _wordPattern = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
final RegExp _phraseGap = RegExp(r'^(?:\s+|-)$');

/// Unaccented words that are common English searches with a different or already-English meaning, so typing them in
/// plain ASCII must stay as typed instead of switching to another category tag.
const Set<String> _keepPlainEnglishWords = <String>{'animal', 'game', 'mode', 'panorama', 'retro', 'robot', 'sport'};

bool searchesInEnglish(AppLocalizations l10n) => l10n.localeName.startsWith('en');

bool _usesRomancePlurals(AppLocalizations l10n) => l10n.localeName.startsWith('es') || l10n.localeName.startsWith('pt');

/// [query] with the category, colour and style words of the app language in English, because the walls are tagged in
/// English. Unknown words and surrounding operators stay as they are.
String englishSearchQuery(String query, AppLocalizations l10n) {
  if (searchesInEnglish(l10n)) return query;
  final bool romancePlurals = _usesRomancePlurals(l10n);
  final Map<String, String> english = _englishNames(l10n, romancePlurals: romancePlurals);
  final List<RegExpMatch> words = _wordPattern.allMatches(query).toList(growable: false);
  if (words.isEmpty) return query;
  final StringBuffer out = StringBuffer();
  int cursor = 0;
  bool changed = false;
  int start = 0;
  while (start < words.length) {
    int maxEnd = math.min(words.length, start + _longestPhrase);
    for (int i = start; i + 1 < maxEnd; i++) {
      if (!_phraseGap.hasMatch(query.substring(words[i].end, words[i + 1].start))) {
        maxEnd = i + 1;
        break;
      }
    }
    int end = maxEnd;
    String? name;
    while (end > start) {
      final String rawSpan = query.substring(words[start].start, words[end - 1].end);
      final String phrase = _fold(<String>[for (int i = start; i < end; i++) words[i].group(0)!].join(' '));
      if (_keepPlainEnglishWords.contains(rawSpan.toLowerCase())) {
        end--;
        continue;
      }
      final String? match = _lookUp(english, phrase, romancePlurals: romancePlurals);
      if (match != null) {
        if (rawSpan.toLowerCase() != match.toLowerCase()) {
          name = match;
        }
        break;
      }
      end--;
    }
    if (name != null) {
      out
        ..write(query.substring(cursor, words[start].start))
        ..write(name);
      cursor = words[end - 1].end;
      changed = true;
      start = end;
    } else {
      start += end > start ? end - start : 1;
    }
  }
  if (!changed) return query;
  out.write(query.substring(cursor));
  return out.toString();
}

Map<String, String> _englishNames(AppLocalizations l10n, {required bool romancePlurals}) {
  final Map<String, String> exact = <String, String>{};
  final Map<String, String> singular = <String, String>{};
  void add(String label, String name) {
    final String key = _fold(_words(label).join(' '));
    exact.putIfAbsent(key, () => name);
    if (romancePlurals && !key.contains(' ')) {
      for (final String form in _labelSingularForms(key)) {
        singular.putIfAbsent(form, () => name);
      }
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

String? _lookUp(Map<String, String> english, String phrase, {required bool romancePlurals}) {
  if (english[phrase] case final String name) return name;
  if (!romancePlurals || phrase.contains(' ')) return null;
  for (final String form in _querySingularForms(phrase)) {
    if (english[form] case final String name) return name;
  }
  return null;
}

List<String> _words(String text) => <String>[
  for (final String word in text.split(searchWordSeparators))
    if (word.isNotEmpty) word,
];

String _fold(String text) => text
    .toLowerCase()
    .replaceAll(_combiningMarks, '')
    .replaceAllMapped(_accentedLetter, (match) => _plainLetters[match[0]]!);

/// Spanish and Portuguese label singulars: `coches` -> `coche`, `flores` -> `flor`. Only strips `-es` after a
/// consonant that takes `-es` (`r`, `l`, `n`, `d`), so `esportes` does not index `esport` and `nubes` does not index
/// `nub`.
List<String> _labelSingularForms(String word) => <String>[
  if (word.length > 4 && word.endsWith('s')) word.substring(0, word.length - 1),
  if (word.length > 4 && word.endsWith('es') && _takesEsPlural(word[word.length - 3]))
    word.substring(0, word.length - 2),
];

/// Spanish and Portuguese query singulars: `bosques` -> `bosque`, `azules` -> `azul`, `grises` -> `gris`.
List<String> _querySingularForms(String word) => <String>[
  if (word.length > 4 && word.endsWith('s')) word.substring(0, word.length - 1),
  if (word.length > 4 && word.endsWith('es') && (_takesEsPlural(word[word.length - 3]) || word[word.length - 3] == 's'))
    word.substring(0, word.length - 2),
];

bool _takesEsPlural(String ch) => ch == 'r' || ch == 'l' || ch == 'n' || ch == 'd';
