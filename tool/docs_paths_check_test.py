"""Fixtures for tool/docs_paths_check.py. Temp git repos only, no network."""

import contextlib
import io
from pathlib import Path
import subprocess
import tempfile
import unittest

from tool import docs_paths_check


class DocsPathsCheckTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        subprocess.run(['git', 'init', '-q'], cwd=self.root, check=True)
        (self.root / '.gitignore').write_text('lib/secret.dart\nfunctions/node_modules/**\n')
        (self.root / 'lib').mkdir()
        (self.root / 'lib/real.dart').write_text('')

    def tearDown(self):
        self.tmp.cleanup()

    def run_check(self, doc):
        (self.root / 'CLAUDE.md').write_text(doc)
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = docs_paths_check.main(['check', '--root', str(self.root)])
        return code, err.getvalue()

    def test_a_missing_path_fails_and_names_the_doc_line(self):
        code, err = self.run_check('See `lib/real.dart`.\nSee `lib/gone.dart`.\n')
        self.assertEqual(code, 1)
        self.assertIn('CLAUDE.md:2: missing path lib/gone.dart', err)

    def test_existing_ignored_and_non_path_tokens_pass(self):
        code, err = self.run_check('`lib/real.dart:12` `lib/secret.dart` `make get` `lib/<feature>/x.dart`\n')
        self.assertEqual((code, err), (0, ''))

    def test_a_symlinked_node_modules_does_not_hide_the_other_ignored_paths(self):
        # A worktree links functions/node_modules to the main checkout. Git refuses any path under it, and a dangling
        # link (the main checkout was swept) does not exist. Neither may turn ignored paths into missing ones.
        (self.root / 'functions').mkdir()
        (self.root / 'functions/node_modules').symlink_to(self.root / 'no-such-dir')
        code, err = self.run_check('`functions/node_modules/` `lib/secret.dart` `lib/gone.dart`\n')
        self.assertEqual(code, 1)
        self.assertEqual(err.strip().splitlines(), ['CLAUDE.md:1: missing path lib/gone.dart'])

    def test_no_docs_found_fails(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.assertEqual(docs_paths_check.main(['check', '--root', str(self.root)]), 1)
        self.assertIn('No docs found', err.getvalue())


if __name__ == '__main__':
    unittest.main()
