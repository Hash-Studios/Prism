#!/usr/bin/env python3
"""UI rules from docs/agents/design-system.md as a guard, with a per-file baseline.

Usage: python3 tool/ui_rules_guard.py [--update-baseline] [--root DIR]
Fails when a file has more hits for a rule than tool/ui_rules_baseline.json allows.
"""
import json
import re
import sys
from pathlib import Path

GENERATED = ('.g.dart', '.freezed.dart', '.gr.dart', '.config.dart')
BANNED = {
    'AlertDialog': 'showPrismConfirm',
    'showDialog': 'showPrismConfirm or showPrismSheet',
    'showModalBottomSheet': 'showPrismSheet',
    'SnackBar': 'toasts.success / toasts.error',
    'MaterialButton': 'PrismButton',
    'ElevatedButton': 'PrismButton',
    'ListTile': 'PrismRow',
    'RefreshIndicator': 'PrismRefresh',
}
# rule -> (regex, fix, dirs). A rule matches line by line; comments and string literals are skipped.
LINE_RULES = {
    # A call, with or without type arguments: showDialog(, showModalBottomSheet<void>(.
    **{f'banned-{name}': (rf'\b{name}\s*(?:<[^()]*>)?\s*\(', f'use {fix}', ('lib/features',))
       for name, fix in BANNED.items()},
    'curves-ease-in': (r'\bCurves\.easeIn\b(?!\w)', 'use a PrismMotion curve (never Curves.easeIn)', ('lib',)),
    'font-weight-thin': (r'\bFontWeight\.w[1-4]00\b', 'use w500 or heavier (w500 is regular)', ('lib/features',)),
    'raw-colour': (r'\bColors\.(?!transparent\b)[A-Za-z]\w*|\bColor\(0x', 'use Theme.of(context).colorScheme',
                   ('lib/features',)),
}
ICON_BUTTON_DIRS = ('lib/features', 'lib/core/widgets')
# A string literal, so `//` inside 'https://...' is not read as a comment.
STRING = re.compile(r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"")


# Text that every match of a rule contains. Skipping the other files and lines first saves most of the time.
KEYWORDS = {
    **{f'banned-{name}': name for name in BANNED},
    'curves-ease-in': 'Curves.easeIn',
    'font-weight-thin': 'FontWeight.w',
    'raw-colour': 'Color',
}


def dart_files(root, directory):
    """[(path, text)] of the hand-written Dart files in a directory."""
    return [(path, path.read_text(encoding='utf-8')) for path in sorted((root / directory).rglob('*.dart'))
            if not path.name.endswith(GENERATED)]


def call_args(text, open_index):
    """Text inside the balanced parentheses that start at text[open_index]."""
    depth = 0
    for i in range(open_index, len(text)):
        if text[i] == '(':
            depth += 1
        elif text[i] == ')':
            depth -= 1
            if depth == 0:
                return text[open_index + 1:i]
    return text[open_index + 1:]


def scan(root):
    """Return {rule: {relative file: [line numbers]}}."""
    hits = {}
    files = {d: dart_files(root, d) for d in {d for _, _, dirs in LINE_RULES.values() for d in dirs} | set(ICON_BUTTON_DIRS)}

    def add(rule, path, line):
        hits.setdefault(rule, {}).setdefault(path.relative_to(root).as_posix(), []).append(line)

    for rule, (pattern, _, dirs) in LINE_RULES.items():
        regex = re.compile(pattern)
        keyword = KEYWORDS[rule]
        for path, text in (file for d in dirs for file in files[d]):
            if keyword not in text:
                continue
            for number, line in enumerate(text.splitlines(), 1):
                if keyword in line and regex.search(STRING.sub("''", line).split('//')[0]):
                    add(rule, path, number)
    for path, text in (file for d in ICON_BUTTON_DIRS for file in files[d]):
        for match in re.finditer(r'(?<![\w.])IconButton(?:\.(?:filled|filledTonal|outlined))?\(', text):
            if not re.search(r'\btooltip\s*:', call_args(text, match.end() - 1)):
                add('icon-button-tooltip', path, text.count('\n', 0, match.start()) + 1)
    return hits


def fix_for(rule):
    if rule == 'icon-button-tooltip':
        return 'give IconButton a tooltip: argument (or use PrismIconButton)'
    return LINE_RULES[rule][1]


def main(argv):
    root = Path(argv[argv.index('--root') + 1]) if '--root' in argv else Path(__file__).resolve().parents[1]
    baseline_path = root / 'tool/ui_rules_baseline.json'
    # A moved or renamed directory would make every rule pass with nothing scanned.
    scanned = {d for _, _, dirs in LINE_RULES.values() for d in dirs} | set(ICON_BUTTON_DIRS)
    absent = sorted(d for d in scanned if not (root / d).is_dir())
    if absent:
        print(f'UI rules guard scans nothing in {", ".join(absent)}; update the globs in tool/ui_rules_guard.py.',
              file=sys.stderr)
        return 1
    hits = scan(root)
    counts = {rule: {f: len(lines) for f, lines in files.items()} for rule, files in sorted(hits.items())}
    if '--update-baseline' in argv:
        baseline_path.write_text(json.dumps(counts, indent=2, sort_keys=True) + '\n', encoding='utf-8')
        print(f'Baseline written: {sum(sum(f.values()) for f in counts.values())} hits.')
        return 0
    baseline = json.loads(baseline_path.read_text(encoding='utf-8')) if baseline_path.exists() else {}
    failures = []
    for rule, files in hits.items():
        for file, lines in files.items():
            allowed = baseline.get(rule, {}).get(file, 0)
            if len(lines) > allowed:
                # ponytail: reports every hit in the file, not only the new ones; counts cannot tell which are new.
                failures += [f'{file}:{n}: {rule}: {fix_for(rule)} ({len(lines)} hits, baseline {allowed})'
                             for n in lines]
    for failure in failures:
        print(failure, file=sys.stderr)
    if failures:
        print('Fix the code first. If a hit is deliberate, run: python3 tool/ui_rules_guard.py --update-baseline',
              file=sys.stderr)
        return 1
    print('UI rules guard OK.')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
