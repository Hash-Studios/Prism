"""Fixtures for tool/check_store_listings.py. No network."""

import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest

from tool import check_store_listings

INFO = {'name': 'Prism: AI & 4K Wallpapers', 'subtitle': 'Widgets and lock screen'}
VERSION = {'description': 'Todo en un lugar.', 'keywords': 'amoled,backgrounds,anime', 'promotionalText': 'New.',
           'whatsNew': 'Folders.'}
CAPTIONS = {**{shot: {'headline': 'Find your vibe', 'subline': 'Walls.'} for shot in (
    'hero', 'ai', 'feed', 'preview', 'color', 'collections', 'daily', 'creators')}, 'feature': {'headline': 'Walls.'}}
PLAY = {'title': 'Prism: AI & 4K Wallpapers', 'short_description': 'Walls.', 'full_description': 'Walls.'}


def run(info=None, version=None, play=None, captions=None, omit=(), raw_captions=None):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / 'app-store/app-info').mkdir(parents=True)
        (root / 'app-store/version/3.18.0').mkdir(parents=True)
        (root / 'app-store/version/3.8.0').mkdir(parents=True)
        info_data = {**INFO, **(info or {})}
        version_data = {**VERSION, **(version or {})}
        for section, field in omit:
            {'info': info_data, 'version': version_data}[section].pop(field)
        (root / 'app-store/app-info/en-US.json').write_text(json.dumps(info_data))
        (root / 'app-store/version/3.18.0/en-US.json').write_text(json.dumps(version_data))
        (root / 'app-store/version/3.8.0/en-US.json').write_text(json.dumps({'keywords': 'wallpaper,' * 30}))
        (root / 'play/en-US').mkdir(parents=True)
        for field, text in {**PLAY, **(play or {})}.items():
            (root / f'play/en-US/{field}.txt').write_text(text + '\n')
        (root / 'screenshot-captions').mkdir()
        captions_data = {**CAPTIONS, **(captions or {})} if raw_captions is None else raw_captions
        (root / 'screenshot-captions/en-US.json').write_text(json.dumps(captions_data))
        err = io.StringIO()
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
            code = check_store_listings.main(['check', str(root)])
        return code, err.getvalue()


class CheckStoreListingsTest(unittest.TestCase):
    def test_valid_listing_passes_and_only_the_latest_version_is_checked(self):
        self.assertEqual(run(), (0, ''))

    def test_readme_locale_row_needs_its_folders(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'README.md').write_text('| Market | App Store | Play | Captions |\n|---|---|---|---|\n'
                                            '| Mexico | `es-MX` | `es-419` | `es-MX` |\n')
            errors = []
            check_store_listings.check_readme_locales(root, errors)
            self.assertEqual(len(errors), 3)
            (root / 'app-store/app-info').mkdir(parents=True)
            (root / 'app-store/app-info/es-MX.json').write_text('{}')
            (root / 'play/es-419').mkdir(parents=True)
            (root / 'screenshot-captions').mkdir()
            (root / 'screenshot-captions/es-MX.json').write_text('{}')
            errors = []
            check_store_listings.check_readme_locales(root, errors)
            self.assertEqual(errors, [])

    def test_over_limit_fields_fail(self):
        code, err = run(info={'subtitle': 'x' * 31}, play={'short_description': 'y' * 81})
        self.assertEqual(code, 1)
        self.assertIn('subtitle is 31 characters, limit 30', err)
        self.assertIn('short_description is 81 characters, limit 80', err)

    def test_keyword_repeating_a_name_word_or_another_keyword_fails(self):
        code, err = run(version={'keywords': 'wallpaper,anime,anime girl'})
        self.assertEqual(code, 1)
        self.assertIn("keyword word 'wallpaper' repeats a word already in the name or subtitle", err)
        self.assertIn("keyword word 'anime' repeats a word already in the keywords", err)

    def test_devanagari_words_stay_whole(self):
        self.assertEqual(run(info={'subtitle': 'लॉक स्क्रीन विजेट'}, version={'keywords': 'स्क्रीनशॉट,लॉकर'}), (0, ''))
        self.assertIn("'स्क्रीन' repeats", run(info={'subtitle': 'लॉक स्क्रीन'}, version={'keywords': 'स्क्रीन'})[1])

    def test_devanagari_nukta_spellings_are_canonically_equivalent(self):
        # U+0958 (क़) and U+0915 U+093C (क़) are the same written letter.
        self.assertIn("'क़' repeats", run(info={'subtitle': 'क़'}, version={'keywords': 'क़'})[1])

    def test_competitor_names_are_detected_next_to_unicode_punctuation(self):
        variants = ("Zedge's", 'Walli’s', '“Zedge”', '[Wallcraft]', 'Zedge—wallpaper')
        for variant in variants:
            with self.subTest(variant=variant):
                self.assertIn('names a competitor', run(play={'full_description': variant})[1])

    def test_keyword_repetition_is_detected_inside_quotes(self):
        code, err = run(info={'subtitle': '“amoled”'}, version={'keywords': 'amoled'})
        self.assertEqual(code, 1)
        self.assertIn("keyword word 'amoled' repeats a word already in the name or subtitle", err)

    def test_every_text_limit_accepts_exact_and_rejects_over_limit(self):
        field_inputs = {
            'name': ('info', 'name', 30),
            'subtitle': ('info', 'subtitle', 30),
            'keywords': ('version', 'keywords', 100),
            'promotionalText': ('version', 'promotionalText', 170),
            'description': ('version', 'description', 4000),
            'whatsNew': ('version', 'whatsNew', 4000),
            'title': ('play', 'title', 30),
            'short_description': ('play', 'short_description', 80),
            'full_description': ('play', 'full_description', 4000),
        }
        for field, (section, key, limit) in field_inputs.items():
            with self.subTest(field=field, length='exact'):
                kwargs = {section: {key: 'x' * limit}}
                self.assertEqual(run(**kwargs), (0, ''))
            with self.subTest(field=field, length='over'):
                kwargs = {section: {key: 'x' * (limit + 1)}}
                code, err = run(**kwargs)
                self.assertEqual(code, 1)
                self.assertIn(f'{field} is {limit + 1} characters, limit {limit}', err)
        for shot, field, limit in (('hero', 'headline', 30), ('hero', 'subline', 60), ('feature', 'headline', 40)):
            for length in (limit, limit + 1):
                with self.subTest(shot=shot, field=field, length=length):
                    caption = {'headline': 'Short'} if shot == 'feature' else {'headline': 'Short', 'subline': 'Short'}
                    caption[field] = 'x' * length
                    code, err = run(captions={shot: caption})
                    if length == limit:
                        self.assertEqual((code, err), (0, ''))
                    else:
                        self.assertEqual(code, 1)
                        self.assertIn(f'{field} is {limit + 1} characters, limit {limit}', err)

    def test_plural_singular_keyword_stem_matches_and_spanish_todo_is_not_a_placeholder(self):
        code, err = run(info={'subtitle': 'Fondos todo el día'}, version={'keywords': 'fondo'})
        self.assertEqual(code, 1)
        self.assertIn("keyword word 'fondo' repeats", err)
        self.assertNotIn('placeholder', err)

    def test_reviewed_german_and_portuguese_plurals_repeat_singular_keywords(self):
        self.assertIn('keyword word \'hintergründe\' repeats',
                      run(info={'subtitle': 'Hintergrund'}, version={'keywords': 'hintergründe'})[1])
        self.assertIn('keyword word \'papéis\' repeats',
                      run(info={'name': 'Papel de parede'}, version={'keywords': 'papéis'})[1])

    def test_distinct_hindi_terms_and_spanish_todo_are_not_false_positives(self):
        self.assertEqual(run(info={'subtitle': 'लॉक स्क्रीन विजेट'},
                             version={'keywords': 'स्क्रीनशॉट,लॉकर'}), (0, ''))
        self.assertEqual(run(info={'subtitle': 'Todo el día'}, version={'keywords': 'fondos,amoled'}), (0, ''))

    def test_spaces_around_commas_fail(self):
        self.assertIn('spaces around commas', run(version={'keywords': 'amoled, anime'})[1])

    def test_competitor_names_and_placeholders_fail(self):
        code, err = run(version={'keywords': 'amoled,zedge'}, play={'full_description': 'Get {count} walls'},
                        captions={'hero': {'headline': 'Better than Walli', 'subline': 'Walls.'}})
        self.assertEqual(code, 1)
        self.assertIn('keywords names a competitor: zedge', err)
        self.assertIn("full_description has a placeholder: '{count}'", err)
        self.assertIn('headline names a competitor: walli', err)

    def test_policy_checks_cover_unlimited_app_store_text_fields(self):
        code, err = run(version={'supportUrl': 'https://zedge.example/{locale}'})
        self.assertEqual(code, 1)
        self.assertIn('supportUrl names a competitor: zedge', err)
        self.assertIn("supportUrl has a placeholder: '{locale}'", err)

    def test_long_caption_fails(self):
        code, err = run(captions={'hero': {'headline': 'h' * 31, 'subline': 's'}})
        self.assertEqual(code, 1)
        self.assertIn('headline is 31 characters, limit 30', err)

    def test_required_fields_cannot_be_missing_or_empty(self):
        code, err = run(info={'name': ''}, version={'whatsNew': ''}, play={'short_description': ''})
        self.assertEqual(code, 1)
        self.assertIn('name is empty', err)
        self.assertIn('whatsNew is empty', err)
        self.assertIn('short_description is empty', err)

        code, err = run(omit=(('info', 'name'), ('version', 'description'), ('version', 'keywords'),
                              ('version', 'whatsNew')))
        self.assertEqual(code, 1)
        for field in ('name', 'description', 'keywords', 'whatsNew'):
            self.assertIn(f'missing required field {field}', err)

        code, err = run(info={'subtitle': None})
        self.assertEqual(code, 1)
        self.assertIn('subtitle must be a non-empty string', err)

    def test_optional_app_store_subtitle_and_promotional_text_may_be_omitted(self):
        self.assertEqual(run(omit=(('info', 'subtitle'), ('version', 'promotionalText'))), (0, ''))
        self.assertEqual(run(info={'subtitle': ''}, version={'promotionalText': ''}), (0, ''))

        code, err = run(info={'subtitle': ' ' * 31}, version={'promotionalText': ' ' * 171})
        self.assertEqual(code, 1)
        self.assertIn('subtitle is 31 characters, limit 30', err)
        self.assertIn('promotionalText is 171 characters, limit 170', err)

    def test_malformed_json_and_missing_caption_fields_fail_cleanly(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'app-store/app-info').mkdir(parents=True)
            (root / 'app-store/version/3.18.0').mkdir(parents=True)
            (root / 'app-store/app-info/en-US.json').write_text('{not json')
            (root / 'app-store/version/3.18.0/en-US.json').write_text(json.dumps(VERSION))
            (root / 'play/en-US').mkdir(parents=True)
            for field, text in PLAY.items():
                (root / f'play/en-US/{field}.txt').write_text(text)
            (root / 'screenshot-captions').mkdir()
            (root / 'screenshot-captions/en-US.json').write_text(json.dumps({'hero': {}}))
            err = io.StringIO()
            with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
                code = check_store_listings.main(['check', str(root)])
            self.assertEqual(code, 1)
            self.assertIn('invalid JSON', err.getvalue())
            self.assertIn('headline must be a non-empty string', err.getvalue())

    def test_empty_store_roots_fail_instead_of_reporting_zero_locales(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for path in ('app-store/app-info', 'app-store/version/3.18.0', 'play', 'screenshot-captions'):
                (root / path).mkdir(parents=True)
            err = io.StringIO()
            with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
                code = check_store_listings.main(['check', str(root)])
            self.assertEqual(code, 1)
            self.assertIn('no App Store locale files', err.getvalue())
            self.assertIn('no Play locales', err.getvalue())
            self.assertIn('no screenshot caption files', err.getvalue())

    def test_zero_limit_is_not_replaced_by_default_field_limit(self):
        errors = []
        check_store_listings.check_text('p', 'headline', 'a', errors, limit=0)
        self.assertEqual(errors, ['p: headline is 1 characters, limit 0'])

    def test_valid_play_override_on_play_eligible_shot_passes(self):
        hero = {
            'headline': 'Find your vibe',
            'subline': 'Walls.',
            'play': {'headline': 'Play headline', 'subline': 'Play subline for Android.'},
        }
        self.assertEqual(run(captions={'hero': hero}), (0, ''))

    def test_play_override_on_feature_or_app_store_only_shot_fails(self):
        code, err = run(captions={'feature': {'headline': 'A', 'play': {'headline': 'B', 'subline': 'C'}}})
        self.assertEqual(code, 1)
        self.assertIn("feature: unknown key 'play'", err)
        self.assertNotIn('feature play:', err)

        preview = {'headline': 'See it', 'subline': 'Preview it.', 'play': {'headline': 'P', 'subline': 'S'}}
        code, err = run(captions={'preview': preview})
        self.assertEqual(code, 1)
        self.assertIn("preview: play override is unused because 'preview' is not in play-phone", err)

    def test_partial_play_override_passes(self):
        # The renderer merges a play override onto the base caption, so one field is enough.
        for play in ({'headline': 'C'}, {'subline': 'C'}):
            with self.subTest(play=play):
                self.assertEqual(run(captions={'hero': {'headline': 'A', 'subline': 'B', 'play': play}}), (0, ''))

    def test_missing_shots_manifest_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            captions = Path(tmp) / 'screenshot-captions'
            captions.mkdir()
            (captions / 'en-US.json').write_text(json.dumps(CAPTIONS))
            errors = []
            check_store_listings.check_captions(captions, errors, shots_manifest=Path(tmp) / 'missing.json')
            self.assertIn(f"{Path(tmp) / 'missing.json'}: shots manifest missing", errors)
            errors = []
            check_store_listings.check_captions(captions, errors, shots_manifest=None)
            self.assertEqual(errors, [])

    def test_caption_shape_errors_fail(self):
        code, err = run(captions={'hero': {'headline': 'A', 'subline': 'B', 'play': {}}})
        self.assertEqual(code, 1)
        self.assertIn('hero: play must override headline or subline', err)

        code, err = run(captions={'hero': {'headline': 'A', 'subline': 'B', 'play': {'extra': 'C'}}})
        self.assertEqual(code, 1)
        self.assertIn('hero: play must override headline or subline', err)
        self.assertIn("hero play: unknown key 'extra'", err)

        code, err = run(captions={'hero': {'headline': 'A', 'subline': 'B', 'play': {'subline': None}}})
        self.assertEqual(code, 1)
        self.assertIn('hero play: subline must be a non-empty string', err)

        code, err = run(captions={'feature': {'headline': 'A', 'subline': 'B'}})
        self.assertEqual(code, 1)
        self.assertIn("feature: unknown key 'subline'", err)

        long_play = {'headline': 'h' * 31, 'subline': 'B'}
        code, err = run(captions={'hero': {'headline': 'A', 'subline': 'B', 'play': long_play}})
        self.assertEqual(code, 1)
        self.assertIn('hero play: headline is 31 characters, limit 30', err)

        code, err = run(captions={'hero': 'not an object'})
        self.assertEqual(code, 1)
        self.assertIn('hero: shot must be an object', err)

        code, err = run(captions={'hero': {'headline': 'A', 'subline': 'B', 'play': 'not an object'}})
        self.assertEqual(code, 1)
        self.assertIn('hero: play must be an object', err)

        code, err = run(captions={'hero': {'headline': 'A', 'subline': 'B', 'extra': 'C'}})
        self.assertEqual(code, 1)
        self.assertIn("hero: unknown key 'extra'", err)

        play_extra = {'headline': 'A', 'subline': 'B', 'extra': 'C'}
        code, err = run(captions={'hero': {'headline': 'A', 'subline': 'B', 'play': play_extra}})
        self.assertEqual(code, 1)
        self.assertIn("hero play: unknown key 'extra'", err)

        play_subline_cases = (
            ('s' * 61, 'hero play: subline is 61 characters, limit 60'),
            ('', 'hero play: subline is empty'),
            ('Better than Zedge', 'hero play: subline names a competitor: zedge'),
            ('Get {count} walls', "hero play: subline has a placeholder: '{count}'"),
        )
        for subline, expected in play_subline_cases:
            with self.subTest(subline=subline):
                hero = {'headline': 'A', 'subline': 'B', 'play': {'headline': 'C', 'subline': subline}}
                code, err = run(captions={'hero': hero})
                self.assertEqual(code, 1)
                self.assertIn(expected, err)

    def test_caption_file_shot_ids_must_match_manifest(self):
        code, err = run(raw_captions={'feature': {'headline': 'Hi'}})
        self.assertEqual(code, 1)
        self.assertIn('missing shot ids:', err)
        self.assertIn("'hero'", err)

        code, err = run(raw_captions={})
        self.assertEqual(code, 1)
        self.assertIn('captions must be a non-empty object of shot ids', err)

        code, err = run(raw_captions={k: v for k, v in CAPTIONS.items() if k != 'feature'})
        self.assertEqual(code, 1)
        self.assertIn('missing shot ids:', err)
        self.assertIn("'feature'", err)

        stale = {('folders' if k == 'collections' else k): v for k, v in CAPTIONS.items()}
        code, err = run(raw_captions=stale)
        self.assertEqual(code, 1)
        self.assertIn("missing shot ids: ['collections']", err)
        self.assertIn("unexpected shot ids: ['folders']", err)

    def test_caption_files_must_share_shot_ids(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'a.json').write_text(json.dumps(CAPTIONS))
            (root / 'b.json').write_text(json.dumps({k: v for k, v in CAPTIONS.items() if k != 'creators'}))
            errors = []
            check_store_listings.check_captions(root, errors)
            self.assertTrue(any('missing shot ids' in e and "'creators'" in e for e in errors))

            fallback_errors = []
            check_store_listings.check_captions(root, fallback_errors, shots_manifest=None)
            self.assertTrue(any('shot ids differ' in e and "'creators'" in e for e in fallback_errors))


if __name__ == '__main__':
    unittest.main()
