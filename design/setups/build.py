#!/usr/bin/env python3
"""Builds the Setups prototype into one HTML file. Tokens, component CSS and demo walls come from design/playground.

Usage: python3 design/setups/build.py
"""
import base64
from pathlib import Path

HERE = Path(__file__).parent
PLAY = HERE.parent / 'playground'


def uri(path, mime):
    return f'data:{mime};base64,{base64.b64encode(path.read_bytes()).decode()}'


def main():
    icons = sorted(set((PLAY / 'icons.txt').read_text(encoding='utf-8').split()) | set((HERE / 'icons.txt').read_text(encoding='utf-8').split()))
    face = uri(PLAY / 'assets/fraunces.woff2', 'font/woff2')
    parts = {
        'ICONS': ','.join(icons),
        'FACES': f'@font-face{{font-family:"Fraunces";font-weight:100 900;font-display:block;src:url({face}) format("woff2")}}',
        'WALLS': '\n'.join(f'.w-{p.stem[2:]}{{background-image:url({uri(p, "image/webp")})}}' for p in sorted((PLAY / 'assets').glob('w-*.webp'))),
        'SYSTEM': (PLAY / 'src/system.css').read_text(encoding='utf-8'),
        'STYLE': (HERE / 'src/setups.css').read_text(encoding='utf-8'),
        'SCRIPT': '\n'.join([f'const COIN = "{uri(PLAY / "assets/coin.webp", "image/webp")}";'] + [p.read_text(encoding='utf-8') for p in (
            PLAY / 'src/tokens.js', PLAY / 'src/screens.js', HERE / 'src/data.js', HERE / 'src/screens.js', HERE / 'src/app.js')]),
    }
    page = (HERE / 'src/page.html').read_text(encoding='utf-8')
    for key, value in parts.items():
        page = page.replace(f'/*{key}*/', value)
    out = HERE / 'prism-setups.html'
    out.write_text(page, encoding='utf-8')
    print(out, f'{len(page) / 1024:.0f} KB')


if __name__ == '__main__':
    main()
