"""Run the test files of one shard, most of them in Flutter's faster test mode.

By default Flutter compiles and starts one program per test file, and that costs more than most of the tests. With
--fast, it compiles the files together and runs each in its own isolate (--experimental-faster-testing).

A file passes in the faster mode only if the report shows that all its tests passed. Every other file runs again in the
default mode, and that run decides. So a test that is too slow next to other isolates does not fail the shard, and a
test that ends the program does not hide the tests after it.
"""

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile

# Isolates share the engine and the process. A loaded font changes the text size in every later file, goldens need exact
# text, and @TestOn can skip a file without a word in the report.
NEEDS_OWN_ENGINE = re.compile(r'FontLoader|loadFontFromList|matchesGoldenFile|Directory\.current|^@TestOn\b', re.M)
# Their real-time limits are too tight next to other isolates.
NEEDS_OWN_ENGINE_FILES = {
    'test/core/persistence/nap_storage_cache_bench_test.dart',
    'test/features/personalized_feed/data/personalized_feed_repository_impl_test.dart',
    'test/features/wallpaper_detail/data/wallpaper_tint_renderer_test.dart',
}
# The faster mode collects no coverage. The others leave tests out, so the report cannot show that a file is complete.
DEFAULT_MODE_FLAGS = re.compile(r'(?:--(?:\w+-)?coverage|--name|-n|--plain-name|-N|--tags|-t|--exclude-tags|-x|--fail-fast'
                                r'|--file-reporter|--total-shards|--shard-index)(?:=|$)')
# More failures than this are not timing. Running them again would only cost time.
MAX_RETRIES = 20
# One program holds all files of a run. CI proved this size.
MAX_FILES = 600
PACKAGE_CONFIG = Path('.dart_tool/package_config.json')


def needs_own_engine(name, seen=None):
    """Follows relative imports, because a font can load in a shared helper."""
    seen = set() if seen is None else seen
    path = Path(os.path.normpath(name))
    if path in seen or not path.is_file():
        return False
    seen.add(path)
    source = path.read_text(encoding='utf-8')
    return (path.as_posix() in NEEDS_OWN_ENGINE_FILES or bool(NEEDS_OWN_ENGINE.search(source))
            or any(needs_own_engine(path.parent / target, seen)
                   for target in re.findall(r"^(?:import|export|part) '([^':]+\.dart)'", source, re.M)))


def passed_files(report, files):
    """Returns the files whose tests all finished without a failure."""
    paths, expected, suite_of, passed, bad = {}, {}, {}, Counter(), set()
    for line in report.read_text(encoding='utf-8').splitlines() if report.exists() else ():
        try:
            event = json.loads(line)
        except ValueError:  # The program ended in the middle of a line.
            break
        kind = event['type']
        if kind == 'suite':
            paths[event['suite']['id']] = Path(event['suite']['path'] or '').resolve()
        elif kind == 'group' and event['group']['parentID'] is None:
            expected[event['group']['suiteID']] = event['group']['testCount']
        elif kind == 'testStart':
            suite_of[event['test']['id']] = event['test']['suiteID']
        elif kind == 'error' or kind == 'testDone' and event['result'] != 'success':
            bad.add(suite_of[event['testID']])
        elif kind == 'testDone' and not event['hidden']:
            passed[suite_of[event['testID']]] += 1
    good = {paths[suite] for suite, count in expected.items() if count and passed[suite] == count and suite not in bad}
    return [name for name in files if Path(name).resolve() in good]


def run_fast(command, files):
    original = PACKAGE_CONFIG.read_text(encoding='utf-8')
    config = json.loads(original)
    # The faster mode copies this file to another folder, where relative paths point to nothing.
    for package in config['packages']:
        if not package['rootUri'].startswith('file:'):
            package['rootUri'] = (PACKAGE_CONFIG.parent / package['rootUri']).resolve().as_uri()
    with tempfile.TemporaryDirectory() as directory:
        report = Path(directory) / 'report.json'
        try:
            PACKAGE_CONFIG.write_text(json.dumps(config, indent=2), encoding='utf-8')
            status = subprocess.run(command + ['--experimental-faster-testing', f'--file-reporter=json:{report}']
                                    + files).returncode
        finally:
            PACKAGE_CONFIG.write_text(original, encoding='utf-8')
        passed = set(passed_files(report, files))
    again = [name for name in files if name not in passed]
    if not again:
        return status
    if len(again) > MAX_RETRIES:
        print(f'{len(again)} files did not pass in the faster mode.', flush=True)
        return 1
    print('These files did not pass in the faster mode. Running them in the default mode, which decides:', *again,
          sep='\n  ', flush=True)
    return subprocess.run(command + again).returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--total-shards', type=int, required=True)
    parser.add_argument('--shard-index', type=int, required=True)
    parser.add_argument('--fast', action='store_true')
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.total_shards <= 0 or not 0 <= args.shard_index < args.total_shards:
        parser.error('Require total-shards > 0 and 0 <= shard-index < total-shards.')
    command = args.command[1:] if args.command[:1] == ['--'] else args.command
    if not command:
        parser.error('Pass the Flutter test command after --.')
    files = sorted(str(path) for path in Path('test').rglob('*_test.dart') if path.is_file())
    selected = files[args.shard_index::args.total_shards]
    if not selected:
        parser.error('The shard has no test files; check the working directory and shard count.')
    print(f'Flutter shard {args.shard_index}/{args.total_shards}: {len(selected)}/{len(files)} files', flush=True)
    if not args.fast or os.name == 'nt' or any(DEFAULT_MODE_FLAGS.match(arg) for arg in command):
        os.execvp(command[0], command + selected)
    # As an exception, so that run_fast stops Flutter and restores the package config.
    signal.signal(signal.SIGTERM, lambda number, _: sys.exit(128 + number))
    own = [name for name in selected if needs_own_engine(name)]
    fast = [name for name in selected if name not in own]
    print(f'{len(fast)} files in the faster mode, {len(own)} in the default mode', flush=True)
    # Run every part, so one failure does not hide another.
    codes = [run_fast(command, fast[i:i + MAX_FILES]) for i in range(0, len(fast), MAX_FILES)]
    if own:
        codes.append(subprocess.run(command + own).returncode)
    raise SystemExit(1 if any(codes) else 0)


if __name__ == '__main__':
    main()
