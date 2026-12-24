import 'package:Prism/features/user_search/data/search_query_language.dart';
import 'package:Prism/features/user_search/data/search_tags.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AppLocalizations l10n(String language) => lookupAppLocalizations(Locale(language));

  test('translated category, colour and style words become their English names', () {
    for (final (String language, String query, String expected) in <(String, String, String)>[
      ('es', 'bosque', 'Forest'),
      ('es', 'Bosque negro', 'Forest Black'),
      ('es', 'acuarela', 'Watercolor'),
      ('es', 'bajo el mar', 'Under the Sea'),
      ('es', 'verde azulado', 'Teal'),
      ('pt', 'floresta', 'Forest'),
      ('de', 'Wald', 'Forest'),
      ('de', '3D-Rendering', '3D Render'),
      ('hi', 'जंगल', 'Forest'),
      ('hi', 'समुद्र के नीचे', 'Under the Sea'),
      ('id', 'hutan', 'Forest'),
      ('id', 'merah muda', 'Pink'),
      ('id', 'merah', 'Red'),
    ]) {
      expect(englishSearchQuery(query, l10n(language)), expected, reason: '$language: $query');
    }
  });

  test('missing accents, plurals and singulars still match', () {
    expect(englishSearchQuery('oceano', l10n('es')), 'Ocean');
    expect(englishSearchQuery('bosques', l10n('es')), 'Forest');
    expect(englishSearchQuery('flor', l10n('es')), 'Flowers');
    expect(englishSearchQuery('coche rojo', l10n('es')), 'Cars Red');
    expect(englishSearchQuery('weiss', l10n('de')), 'White');
  });

  test('unknown words stay as typed', () {
    expect(englishSearchQuery('Zelda bosque', l10n('es')), 'Zelda Forest');
    expect(englishSearchQuery('  +gatos -perros ', l10n('es')), '  +gatos -perros ');
    expect(englishSearchQuery('', l10n('es')), '');
  });

  test('an English app never changes the query', () {
    expect(englishSearchQuery('bosque', l10n('en')), 'bosque');
  });

  test('the English quick tags keep their meaning in every language', () {
    for (final Locale locale in AppLocalizations.supportedLocales) {
      for (final String tag in curatedSearchTags) {
        expect(englishSearchQuery(tag, lookupAppLocalizations(locale)), tag, reason: '$locale: $tag');
      }
    }
  });
}
