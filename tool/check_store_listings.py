#!/usr/bin/env python3
"""Check the store listing files in metadata/ against the App Store and Google Play limits.

Usage: python3 tool/check_store_listings.py [metadata_dir]
"""

import json
import re
import sys
import unicodedata
from pathlib import Path

LIMITS = {
    'name': 30,
    'subtitle': 30,
    'keywords': 100,
    'promotionalText': 170,
    'description': 4000,
    'whatsNew': 4000,
    'title': 30,
    'short_description': 80,
    'full_description': 4000,
    # Prism's own rule, so a caption stays readable on a phone screenshot.
    'headline': 30,
    'subline': 60,
    'feature': 40,
}
SHOT_FIELDS = ('headline', 'subline')
PLAY_FILES = ('title', 'short_description', 'full_description')
SHOTS_MANIFEST = Path(__file__).resolve().parent / 'store_art/shots.json'
COMPETITORS = {
    'abstruct', 'backdrops', 'everpix', 'iscreen', 'minipaper', 'muzei', 'myscreen', 'tapet', 'themify',
    'unsplash', 'vellum', 'walldrobe', 'wallcandy', 'wallcraft', 'walley', 'walli', 'wallaroo', 'wallpics',
    'wallspark', 'wallspy', 'walltanic', 'wlppr', 'zedge',
}
STEM_EQUIVALENTS = {'hintergründe': 'hintergrund', 'papéis': 'papel'}
LEFTOVER = re.compile(r'\{[^}]*\}|\bTODO\b|\bTBD\b|\bXXX\b|[Ll]orem ipsum')


def words(text):
    normalized = unicodedata.normalize('NFC', text).lower()
    result = []
    current = []
    for character in normalized:
        if unicodedata.category(character)[0] in {'L', 'N', 'M'}:
            current.append(character)
        elif current:
            result.append(''.join(current))
            current = []
    if current:
        result.append(''.join(current))
    return result


def stem(word):
    if word in STEM_EQUIVALENTS:
        return STEM_EQUIVALENTS[word]
    return word[:-1] if len(word) > 3 and word.endswith('s') else word


def check_text(path, field, text, errors, allow_empty=False, limit=None):
    if not isinstance(text, str):
        errors.append(f'{path}: {field} must be a non-empty string')
        return
    if limit is None:
        limit = LIMITS.get(field)
    if limit is not None and len(text) > limit:
        errors.append(f'{path}: {field} is {len(text)} characters, limit {limit}')
    if not text.strip():
        if not allow_empty:
            errors.append(f'{path}: {field} is empty')
        return
    if LEFTOVER.search(text):
        errors.append(f'{path}: {field} has a placeholder: {LEFTOVER.search(text).group(0)!r}')
    brands = COMPETITORS.intersection(words(text))
    if brands:
        errors.append(f'{path}: {field} names a competitor: {", ".join(sorted(brands))}')


def check_keywords(path, keywords, name, subtitle, errors):
    if not isinstance(keywords, str) or not isinstance(name, str) or not isinstance(subtitle, str):
        return
    if keywords != keywords.strip() or re.search(r'\s,|,\s', keywords):
        errors.append(f'{path}: keywords have spaces around commas, which waste characters')
    seen = {stem(w): 'name or subtitle' for w in words(f'{name} {subtitle}')}
    for term in keywords.split(','):
        if not term.strip():
            errors.append(f'{path}: keywords have an empty term')
        for word in words(term):
            if stem(word) in seen:
                errors.append(f'{path}: keyword word {word!r} repeats a word already in the {seen[stem(word)]}')
            seen.setdefault(stem(word), 'keywords')


def latest_version_dir(app_store):
    versions = [p for p in (app_store / 'version').glob('*') if p.is_dir()]
    return max(versions, key=lambda p: [int(n) for n in re.findall(r'\d+', p.name)], default=None)


def read_json(path, errors):
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        errors.append(f'{path}: invalid JSON: {exc}')
        return None
    if not isinstance(data, dict):
        errors.append(f'{path}: JSON root must be an object')
        return None
    return data


def check_required_fields(path, data, fields, errors):
    for field in fields:
        if field not in data:
            errors.append(f'{path}: missing required field {field}')


def check_app_store(app_store, errors):
    version_dir = latest_version_dir(app_store)
    if version_dir is None:
        errors.append(f'{app_store}: no version directory')
        return 0
    infos = {p.stem: p for p in (app_store / 'app-info').glob('*.json')}
    versions = {p.stem: p for p in version_dir.glob('*.json')}
    if not infos:
        errors.append(f'{app_store}: no App Store locale files')
    if not versions:
        errors.append(f'{version_dir}: no version locale files')
    for locale in sorted(infos.keys() ^ versions.keys()):
        errors.append(f'{app_store}: locale {locale} needs both app-info and version/{version_dir.name} files')
    for locale in sorted(infos.keys() & versions.keys()):
        info = read_json(infos[locale], errors)
        version = read_json(versions[locale], errors)
        if info is None or version is None:
            continue
        check_required_fields(infos[locale], info, ('name',), errors)
        check_required_fields(versions[locale], version,
                              ('description', 'keywords', 'whatsNew'), errors)
        for path, data in ((infos[locale], info), (versions[locale], version)):
            for field, text in data.items():
                optional_field = field in {'subtitle', 'promotionalText'}
                check_text(path, field, text, errors, allow_empty=optional_field or field not in LIMITS)
        check_keywords(versions[locale], version.get('keywords', ''), info.get('name', ''),
                       info.get('subtitle', ''), errors)
    return len(infos.keys() & versions.keys())


def check_play(play, errors):
    locales = sorted(p for p in play.glob('*') if p.is_dir())
    if not locales:
        errors.append(f'{play}: no Play locales')
    for locale in locales:
        for field in PLAY_FILES:
            path = locale / f'{field}.txt'
            if not path.is_file():
                errors.append(f'{path}: missing')
                continue
            try:
                text = path.read_text(encoding='utf-8')
            except (OSError, UnicodeError) as exc:
                errors.append(f'{path}: could not read text: {exc}')
                continue
            check_text(path, field, text.rstrip('\n'), errors)
    return len(locales)


def load_shots_manifest(path, errors):
    if path is None:
        return None, None
    path = Path(path)
    if not path.is_file():
        errors.append(f'{path}: shots manifest missing')
        return None, None
    data = read_json(path, errors)
    if data is None:
        return None, None
    shots = data.get('shots')
    if not isinstance(shots, list) or not all(
        isinstance(shot, dict) and isinstance(shot.get('id'), str)
        and ('sets' not in shot or isinstance(shot['sets'], list))
        for shot in shots
    ):
        errors.append(f'{path}: shots must be a list of shot objects')
        return None, None
    expected_ids = {shot['id'] for shot in shots} | {'feature'}
    play_shot_ids = {shot['id'] for shot in shots if 'sets' not in shot or 'play-phone' in shot['sets']}
    return expected_ids, play_shot_ids


def check_shot(path, shot_id, shot, errors, play_shot_ids=None):
    where = f'{path} {shot_id}'
    if not isinstance(shot, dict):
        errors.append(f'{where}: shot must be an object')
        return
    fields = ('headline',) if shot_id == 'feature' else SHOT_FIELDS
    allowed = set(fields) | ({'play'} if shot_id != 'feature' else set())
    for extra in sorted(set(shot) - allowed):
        errors.append(f'{where}: unknown key {extra!r}')
    for field in fields:
        # The feature graphic headline has its own, longer limit.
        check_text(where, field, shot.get(field), errors, limit=LIMITS['feature'] if shot_id == 'feature' else None)
    if shot_id != 'feature' and 'play' in shot:
        if play_shot_ids is not None and shot_id not in play_shot_ids:
            errors.append(f'{where}: play override is unused because {shot_id!r} is not in play-phone')
            return
        play = shot['play']
        if not isinstance(play, dict):
            errors.append(f'{where}: play must be an object')
            return
        if not set(play) & set(SHOT_FIELDS):
            errors.append(f'{where}: play must override headline or subline')
        for extra in sorted(set(play) - set(SHOT_FIELDS)):
            errors.append(f'{where} play: unknown key {extra!r}')
        # A partial override is fine: the renderer keeps the base text for any field it leaves out.
        for field in SHOT_FIELDS:
            if field in play:
                check_text(f'{where} play', field, play[field], errors)


def check_captions(captions, errors, shots_manifest=SHOTS_MANIFEST):
    files = sorted(captions.glob('*.json'))
    if not files:
        errors.append(f'{captions}: no screenshot caption files')
    expected_ids, play_shot_ids = load_shots_manifest(shots_manifest, errors)
    reference = None
    for path in files:
        data = read_json(path, errors)
        if data is None:
            continue
        if not data:
            errors.append(f'{path}: captions must be a non-empty object of shot ids')
            continue
        ids = set(data)
        if expected_ids is not None:
            missing = sorted(expected_ids - ids)
            unexpected = sorted(ids - expected_ids)
            if missing:
                errors.append(f'{path}: missing shot ids: {missing}')
            if unexpected:
                errors.append(f'{path}: unexpected shot ids: {unexpected}')
        else:
            if 'feature' not in data:
                errors.append(f'{path}: missing the feature shot')
            if reference is None:
                reference = (path, ids)
            elif ids != reference[1]:
                errors.append(f'{path}: shot ids differ from {reference[0].name}: {sorted(ids ^ reference[1])}')
        for shot_id, shot in data.items():
            check_shot(path, shot_id, shot, errors, play_shot_ids=play_shot_ids)
    return len(files)


def check_readme_locales(root, errors):
    """Every row of the Locales table in README.md has its App Store, Play and caption files."""
    readme = root / 'README.md'
    if not readme.is_file():
        return
    for line in readme.read_text(encoding='utf-8').splitlines():
        cells = re.findall(r'`([^`]+)`', line) if line.startswith('| ') and line.count('|') == 5 else []
        if len(cells) == 3:
            store, play, caption = cells
            for path in (root / f'app-store/app-info/{store}.json', root / f'play/{play}',
                         root / f'screenshot-captions/{caption}.json'):
                if not path.exists():
                    errors.append(f'{readme}: locale row {line.split("|")[1].strip()!r} needs {path}')


def main(argv):
    root = Path(argv[1] if len(argv) > 1 else Path(__file__).resolve().parents[1] / 'metadata')
    errors = []
    counts = (
        check_app_store(root / 'app-store', errors),
        check_play(root / 'play', errors),
        check_captions(root / 'screenshot-captions', errors),
    )
    check_readme_locales(root, errors)
    for error in errors:
        print(f'FAIL: {error}', file=sys.stderr)
    if errors:
        return 1
    print('Store listings OK: {} App Store locales, {} Play locales, {} caption files.'.format(*counts))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
