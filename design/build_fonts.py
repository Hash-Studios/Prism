#!/usr/bin/env python3
"""Builds the design system fonts and the icon class from Google's open source variable fonts.

Usage: uv run --with fonttools python3 design/build_fonts.py
- GoogleSansFlex.ttf: rounded (ROND 100), normal width, upright, weights 400 to 800.
- PrismIcons.ttf: the names in design/icons.txt from Material Symbols Rounded at the weight in design/tokens.json. Each
  name has an outlined glyph, and a filled one at the same code point plus 0x100000.
"""
import json
import re
import tempfile
import urllib.request
from pathlib import Path

from fontTools import merge, subset
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._c_m_a_p import CmapSubtable
from fontTools.varLib import instancer

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = ROOT / 'packages/prism_design'
# Fixed commits, so a later upstream change cannot move a glyph.
TEXT = 'https://github.com/google/fonts/raw/fa826bb2a3e26df8c1bee99351fc0d039aeed7d2/ofl/googlesansflex/GoogleSansFlex%5BROND%2Copsz%2Cslnt%2Cwdth%2Cwght%5D.ttf'
SYMBOLS = 'https://github.com/google/material-design-icons/raw/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7/variablefont/MaterialSymbolsRounded%5BFILL%2CGRAD%2Copsz%2Cwght%5D'
FILLED = 0x100000
MIRRORED = {
    'arrow_back', 'chevron_left', 'chevron_right', 'send', 'logout', 'undo', 'open_in_new',
    'sort', 'trending_up', 'view_list',
}  # in right to left text


def fetch(url, folder):
    path = folder / re.sub(r'\W+', '_', url[-60:])
    if not path.exists():
        urllib.request.urlretrieve(url, path)
    return path


def keep(font, codes, features):
    options = subset.Options(layout_features=features, name_IDs=['*'], notdef_outline=True, hinting=False, glyph_names=False)
    s = subset.Subsetter(options)
    s.populate(unicodes=codes)
    s.subset(font)
    return font


def main():
    tokens = json.loads((ROOT / 'design/tokens.json').read_text())
    names = [n for n in (ROOT / 'design/icons.txt').read_text().split('\n') if n and n[0] != '#']
    folder = Path(tempfile.gettempdir()) / 'prism_design_fonts'
    folder.mkdir(exist_ok=True)

    text = TTFont(fetch(TEXT, folder))
    text = keep(text, set(text.getBestCmap()), ['kern', 'liga', 'calt', 'ccmp', 'locl', 'mark', 'mkmk', 'tnum', 'lnum', 'pnum', 'case'])
    axes = {'opsz': 18, 'wdth': 100, 'slnt': 0, 'ROND': tokens['font']['axes']['ROND'], 'wght': (400, 400, 800)}
    instancer.instantiateVariableFont(text, axes).save(PACKAGE / 'fonts/GoogleSansFlex.ttf')

    codes = dict(line.split() for line in fetch(SYMBOLS + '.codepoints', folder).read_text().splitlines())
    glyphs = {n: int(codes[n], 16) for n in names}
    parts, maps = [], []
    for fill, shift in ((0, 0), (1, FILLED)):
        font = keep(TTFont(fetch(SYMBOLS + '.ttf', folder)), set(glyphs.values()), [])
        font = instancer.instantiateVariableFont(font, {'FILL': fill, 'GRAD': 0, 'opsz': 24, 'wght': tokens['icon']['weight']})
        order, codepoints = font.getGlyphOrder(), font.getBestCmap()
        maps.append({code + shift: order.index(codepoints[code]) for code in set(glyphs.values())})
        for tag in ('GSUB', 'GPOS', 'GDEF', 'vhea', 'vmtx', 'STAT'):
            if tag in font:
                del font[tag]
        parts.append(folder / f'icons-{fill}.ttf')
        font.save(parts[-1])
    icons = merge.Merger().merge([str(p) for p in parts])
    # The merger drops code points past 0xFFFF, so write the character map here. The second font follows the first.
    order, first = icons.getGlyphOrder(), TTFont(parts[0])['maxp'].numGlyphs
    codemap = {code: order[index + first * n] for n, part in enumerate(maps) for code, index in part.items()}
    icons['cmap'].tables = []
    for number, plat, encoding in ((4, 3, 1), (12, 3, 10)):
        table = CmapSubtable.newSubtable(number)
        table.platformID, table.platEncID, table.language = plat, encoding, 0
        table.cmap = {code: glyph for code, glyph in codemap.items() if number == 12 or code <= 0xFFFF}
        icons['cmap'].tables.append(table)
    icons.save(PACKAGE / 'fonts/PrismIcons.ttf')
    saved = TTFont(PACKAGE / 'fonts/PrismIcons.ttf')
    empty = [hex(code) for code, glyph in saved.getBestCmap().items() if not saved['glyf'][glyph].numberOfContours]
    if len(saved.getBestCmap()) != 2 * len(set(glyphs.values())) or empty:
        raise SystemExit(f'the icon font is broken: {len(saved.getBestCmap())} code points, empty {empty}')

    camel = lambda n: re.sub(r'_([a-z0-9])', lambda m: m.group(1).upper(), n)
    rows = []
    for n, code in glyphs.items():
        flip = ', matchTextDirection: true' if n in MIRRORED else ''
        rows.append(f"  static const IconData {camel(n)} = IconData(0x{code:x}, fontFamily: _family, fontPackage: _package{flip});")
        rows.append(f"  static const IconData {camel(n)}Filled = IconData(0x{code + FILLED:x}, fontFamily: _family, fontPackage: _package{flip});")
    (PACKAGE / 'lib/src/tokens/prism_icons.g.dart').write_text(
        '// GENERATED by design/build_fonts.py from design/icons.txt.\n// dart format off\n\n'
        "import 'package:flutter/widgets.dart';\n\n"
        '/// Every icon of the app. Use the filled one for a selected or switched-on state.\n'
        '@staticIconProvider\n'
        'abstract final class PrismIcons {\n'
        "  static const String _family = 'PrismIcons';\n"
        "  static const String _package = 'prism_design';\n\n" + '\n'.join(rows) + '\n}\n')
    for name in ('GoogleSansFlex', 'PrismIcons'):
        print(name, (PACKAGE / f'fonts/{name}.ttf').stat().st_size // 1024, 'KB')


if __name__ == '__main__':
    main()
