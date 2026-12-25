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
    expect(englishSearchQuery('oce\u0301ano', l10n('es')), 'Ocean');
    expect(englishSearchQuery('bosques', l10n('es')), 'Forest');
    expect(englishSearchQuery('flor', l10n('es')), 'Flowers');
    expect(englishSearchQuery('azules', l10n('es')), 'Blue');
    expect(englishSearchQuery('grises', l10n('es')), 'Grey');
    expect(englishSearchQuery('coche rojo', l10n('es')), 'Cars Red');
    expect(englishSearchQuery('weiss', l10n('de')), 'White');
    expect(englishSearchQuery('retrô', l10n('pt')), 'Vintage');
  });

  test('Hindi queries match with combining nukta, precomposed nukta or without nukta', () {
    expect(englishSearchQuery('सफ़ेद', l10n('hi')), 'White');
    expect(englishSearchQuery('सफेद', l10n('hi')), 'White');
    expect(englishSearchQuery('स\u095Eेद', l10n('hi')), 'White');
    expect(englishSearchQuery('फैशन', l10n('hi')), 'Fashion');
    expect(englishSearchQuery('नजारे', l10n('hi')), 'Scenery');
  });

  test('real English search words and non-Romance stems are not rewritten to wrong tags', () {
    for (final (String language, String query) in <(String, String)>[
      ('de', 'dark mode'),
      ('id', 'dark mode'),
      ('id', 'squid game'),
      ('id', 'video games'),
      ('id', 'panorama'),
      ('pt', 'retro wave'),
      ('pt_BR', 'retro wave'),
      ('pt', 'esports'),
      ('es', 'animal crossing'),
      ('es', 'mr robot'),
      ('id', 'mr robot'),
      ('de', 'sport car'),
      ('de', 'grand theft auto'),
      ('es', 'deport'),
      ('es', 'nub'),
      ('de', 'turki'),
      ('de', 'weis'),
      ('id', 'minimali'),
    ]) {
      final List<String> parts = language.split('_');
      final Locale locale = parts.length == 2 ? Locale(parts[0], parts[1]) : Locale(parts[0]);
      expect(englishSearchQuery(query, lookupAppLocalizations(locale)), query, reason: '$language: $query');
    }
  });

  test('unknown words, hyphens and search operators stay as typed', () {
    expect(englishSearchQuery('Zelda bosque', l10n('es')), 'Zelda Forest');
    expect(englishSearchQuery('  +gatos -perros ', l10n('es')), '  +gatos -perros ');
    expect(englishSearchQuery('+bosque -oscuro', l10n('es')), '+Forest -Dark');
    expect(englishSearchQuery('sci-fi bosque', l10n('es')), 'sci-fi Forest');
    expect(englishSearchQuery('+anime -gatos', l10n('es')), '+anime -gatos');
    expect(englishSearchQuery('+verde -azulado', l10n('es')), '+Green -azulado');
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
