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

import http.client
import json
import math
import plistlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.parsers.expat

APP_ID = 6670200846
MIN_INTERVAL_SECONDS = 3.0
STOREFRONTS = {
    'us': 143441, 'gb': 143444, 'in': 143467, 'de': 143443, 'es': 143454,
    'mx': 143468, 'br': 143503, 'pt': 143453, 'id': 143476,
}


class ProbeError(RuntimeError):
    """Raised when an App Store probe response cannot be parsed or validated."""


def _retry_delay(headers, attempt):
    raw = None
    if headers:
        raw = headers.get('Retry-After')
        if raw is None:
            raw = headers.get('retry-after')
    if raw is not None:
        try:
            parsed = float(str(raw).strip())
        except ValueError:
            parsed = None
        if parsed is not None and math.isfinite(parsed) and parsed >= 0:
            return min(60.0, max(1.0, parsed))
    return 5 * (attempt + 1)


def _clean_tsv(value):
    return ' '.join(value.split())


def _usage_error(message):
    print(f'error: {message}\n\n{__doc__.strip()}', file=sys.stderr, flush=True)
    return 2


def get(url, headers=None, *, retries=2, sleep=time.sleep):
    merged_headers = {'User-Agent': 'aso-probe', **(headers or {})}
    total_retries = max(0, retries)
    for attempt in range(total_retries + 1):
        request = urllib.request.Request(url, headers=merged_headers)
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return response.read()
        except urllib.error.HTTPError as exc:
            if exc.code not in (429, 403) or attempt >= total_retries:
                raise
            delay = _retry_delay(exc.headers, attempt)
            exc.close()
            sleep(delay)


def hints(country, term, *, sleep=time.sleep):
    url = (
        'https://search.itunes.apple.com/WebObjects/MZSearchHints.woa/wa/hints?'
        + urllib.parse.urlencode(
            {'clientApplication': 'Software', 'term': term},
            quote_via=urllib.parse.quote,
        )
    )
    raw = get(url, {'X-Apple-Store-Front': str(STOREFRONTS[country])}, sleep=sleep)
    try:
        data = plistlib.loads(raw)
    except (
        plistlib.InvalidFileException,
        xml.parsers.expat.ExpatError,
        ValueError,
        TypeError,
        AttributeError,
    ) as exc:
        raise ProbeError(f'invalid hints plist: {exc}') from exc
    if not isinstance(data, dict):
        raise ProbeError('unexpected hints response shape: expected a plist dict')
    raw_hints = data.get('hints', [])
    if not isinstance(raw_hints, list):
        raise ProbeError('unexpected hints response shape: expected hints to be a list')
    return [
        hint['term']
        for hint in raw_hints
        if isinstance(hint, dict) and isinstance(hint.get('term'), str)
    ]


def rank(country, term, *, sleep=time.sleep):
    url = 'https://itunes.apple.com/search?' + urllib.parse.urlencode(
        {'term': term, 'country': country, 'entity': 'software', 'limit': 200},
    )
    raw = get(url, sleep=sleep)
    try:
        data = json.loads(raw)
    except (UnicodeDecodeError, json.JSONDecodeError, ValueError, TypeError) as exc:
        raise ProbeError(f'invalid search JSON: {exc}') from exc
    if not isinstance(data, dict) or not isinstance(data.get('results'), list):
        raise ProbeError(
            'unexpected search response shape: expected a JSON object with a results list',
        )
    ids = [result.get('trackId') for result in data['results'] if isinstance(result, dict)]
    return (ids.index(APP_ID) + 1 if APP_ID in ids else None), len(ids)


def main(argv=None, *, sleep=time.sleep, monotonic=time.monotonic):
    args = sys.argv[1:] if argv is None else list(argv)
    if '-h' in args or '--help' in args:
        print(__doc__.strip(), flush=True)
        return 0
    if len(args) < 3:
        return _usage_error('expected <mode> <country> <term> [term ...]')
    mode, country, terms = args[0], args[1].lower(), args[2:]
    if mode not in ('hints', 'rank'):
        return _usage_error(f'unknown mode {mode!r}; expected hints or rank')
    if country not in STOREFRONTS:
        valid = ', '.join(sorted(STOREFRONTS))
        return _usage_error(f'unknown storefront {args[1]!r}; valid storefronts: {valid}')
    if any(not term.strip() for term in terms):
        return _usage_error('search terms must be non-empty')

    failed = False
    last_index = len(terms) - 1
    for index, term in enumerate(terms):
        started = monotonic() if index < last_index else None
        try:
            if mode == 'hints':
                suggestions = hints(country, term, sleep=sleep)
                print(
                    f"{_clean_tsv(term)}\t{' | '.join(_clean_tsv(item) for item in suggestions)}",
                    flush=True,
                )
            else:
                position, total = rank(country, term, sleep=sleep)
                if position is not None:
                    rank_text = str(position)
                elif total > 0:
                    rank_text = f'>{total}'
                else:
                    rank_text = 'not found'
                print(f'{country}\t{_clean_tsv(term)}\t{rank_text}', flush=True)
        except (
            ProbeError,
            urllib.error.HTTPError,
            urllib.error.URLError,
            http.client.HTTPException,
            TimeoutError,
            OSError,
        ) as exc:
            print(f'error ({country}, {term!r}): {exc}', file=sys.stderr, flush=True)
            failed = True
        if started is not None:
            remaining = MIN_INTERVAL_SECONDS - (monotonic() - started)
            if remaining > 0:
                sleep(remaining)
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
