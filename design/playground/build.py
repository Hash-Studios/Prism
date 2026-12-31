#!/usr/bin/env python3
"""Builds the design system page into one HTML file with every font and image inside.

Usage: python3 design/playground/build.py
"""
import base64
from pathlib import Path

HERE = Path(__file__).parent
SRC, ASSETS = HERE / 'src', HERE / 'assets'
FACES = [('Proxima Nova', w, f'proxima-{w}') for w in (500, 600, 700, 800)] + [
    ('Satoshi', w, f'satoshi-{w}') for w in (400, 500, 700)] + [('Fraunces', '100 900', 'fraunces')]


def uri(path, mime):
    return f'data:{mime};base64,{base64.b64encode(path.read_bytes()).decode()}'


def main():
    js = '\n'.join((SRC / f'{n}.js').read_text() for n in ('tokens', 'screens', 'app'))
    names = (HERE / 'icons.txt').read_text().split()
    faces = ''.join(f'@font-face{{font-family:"{f}";font-weight:{w};font-display:block;src:url({uri(ASSETS / (n + ".woff2"), "font/woff2")}) format("woff2")}}\n' for f, w, n in FACES)
    walls = ''.join(f'.w-{p.stem[2:]}{{background-image:url({uri(p, "image/webp")})}}\n' for p in sorted(ASSETS.glob('w-*.webp')))
    parts = {'ICONS': ','.join(sorted(set(names))), 'FACES': faces, 'WALLS': walls, 'SYSTEM': (SRC / 'system.css').read_text(),
             'SCRIPT': f'const COIN = "{uri(ASSETS / "coin.webp", "image/webp")}";\n' + js}
    page = (SRC / 'page.html').read_text()
    for key, value in parts.items():
        page = page.replace(f'/*{key}*/', value)
    head, rest = page.split('</style>', 1)
    full = ('<!doctype html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">\n'
            '<style>:root{color-scheme:light}body{margin:0}[hidden]{display:none!important}img{max-width:100%}</style>\n' + head + '</style></head><body>' + rest + '</body></html>\n')
    out = HERE / 'prism-design-system.html'
    out.write_text(full)
    print(out, f'{len(full) / 1024:.0f} KB')


if __name__ == '__main__':
    main()
