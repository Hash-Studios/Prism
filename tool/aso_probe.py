#!/usr/bin/env python3
"""Measure App Store search demand and Prism's rank, per storefront.

Apple shows no search volume without an Apple Ads account. Two public signals stand in:
- hints: Apple's search autocomplete. A term Apple suggests is a term people type,
  and suggestions come back in order of popularity.
- rank: Prism's position in the App Store search results for a term (top 200), from
  the iTunes Search API. Run before and after a listing change to see if it moved.

Usage:
  python3 tool/aso_probe.py hints us wallpaper "live wallpaper"
  python3 tool/aso_probe.py rank us wallpaper "lock screen" > before.tsv
"""

import json
import plistlib
import sys
import time
import urllib.parse
import urllib.request

APP_ID = 6670200846
STOREFRONTS = {
    'us': 143441, 'gb': 143444, 'in': 143467, 'de': 143443, 'es': 143454,
    'mx': 143468, 'br': 143503, 'pt': 143453, 'id': 143476,
}


def get(url, headers=None):
    request = urllib.request.Request(url, headers={'User-Agent': 'aso-probe', **(headers or {})})
    with urllib.request.urlopen(request, timeout=30) as response:
        return response.read()


def hints(country, term):
    url = ('https://search.itunes.apple.com/WebObjects/MZSearchHints.woa/wa/hints?clientApplication=Software&term='
           + urllib.parse.quote(term))
    data = plistlib.loads(get(url, {'X-Apple-Store-Front': str(STOREFRONTS[country])}))
    return [hint['term'] for hint in data.get('hints', [])]


def rank(country, term):
    url = 'https://itunes.apple.com/search?' + urllib.parse.urlencode(
        {'term': term, 'country': country, 'entity': 'software', 'limit': 200})
    results = json.loads(get(url))['results']
    ids = [result['trackId'] for result in results]
    return ids.index(APP_ID) + 1 if APP_ID in ids else None, len(ids)


def main():
    if len(sys.argv) < 4 or sys.argv[1] not in ('hints', 'rank') or sys.argv[2] not in STOREFRONTS:
        sys.exit(__doc__)
    mode, country, terms = sys.argv[1], sys.argv[2], sys.argv[3:]
    for term in terms:
        if mode == 'hints':
            print(f'{term}\t' + ' | '.join(hints(country, term)))
        else:
            position, total = rank(country, term)
            print(f'{country}\t{term}\t{position or f">{total}"}')
        time.sleep(1)  # the iTunes Search API allows about 20 calls a minute


if __name__ == '__main__':
    main()
