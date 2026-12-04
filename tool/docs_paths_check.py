#!/usr/bin/env python3
"""Every backticked repo path in the agent-facing docs must exist.

Usage: python3 tool/docs_paths_check.py [--root DIR]
Prints `doc:line: missing path` and exits 1 when a path is missing.
"""
import re
import subprocess
import sys
from pathlib import Path

DOCS = ('CLAUDE.md', 'AGENTS.md', '.impeccable.md', '.claude/skills/**/*.md', 'docs/**/*.md')
PREFIXES = ('lib/', 'test/', 'tool/', 'functions/', 'web/', 'android/', 'ios/', 'docs/', 'infra/', 'packages/',
            'pigeons/', 'metadata/', '.github/', '.claude/', 'shared/', 'assets/')
SKIP_CHARS = (' ', '<', '*', '{', '…')


def doc_paths(root):
    for pattern in DOCS:
        yield from sorted(p for p in root.glob(pattern) if p.is_file())


def missing(root):
    """Return [(doc, line number, path)] for backticked paths that do not exist."""
    found = []
    for doc in doc_paths(root):
        for number, line in enumerate(doc.read_text(encoding='utf-8').splitlines(), 1):
            for token in re.findall(r'`([^`]+)`', line):
                if not token.startswith(PREFIXES) or any(c in token for c in SKIP_CHARS):
                    continue
                path = re.sub(r'(:\d+(-\d+)?|@[0-9a-f]{7,})$', '', token.rstrip('.,;:)')).rstrip('.,;:)')
                if not (root / path).exists():
                    found.append((doc.relative_to(root).as_posix(), number, path))
    # A path that git ignores (a local secret file, build output) is absent from a clean checkout. That is fine.
    ignored = set(subprocess.run(['git', 'check-ignore', '--stdin'], cwd=root, capture_output=True, text=True,
                                 input='\n'.join(sorted({p for _, _, p in found}))).stdout.split())
    return [f for f in found if f[2] not in ignored]


def main(argv):
    root = Path(argv[argv.index('--root') + 1]) if '--root' in argv else Path(__file__).resolve().parents[1]
    found = missing(root)
    for doc, number, path in found:
        print(f'{doc}:{number}: missing path {path}', file=sys.stderr)
    return 1 if found else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
