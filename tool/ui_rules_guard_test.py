"""Fixtures for tool/ui_rules_guard.py. Temp dirs only, no network."""

import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest

from tool import ui_rules_guard


def run(source, baseline=None, path='lib/features/a/views/a.dart'):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / 'tool').mkdir()
        (root / 'tool/ui_rules_baseline.json').write_text(json.dumps(baseline or {}))
        file = root / path
        file.parent.mkdir(parents=True)
        file.write_text(source)
        err = io.StringIO()
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
            code = ui_rules_guard.main(['guard', '--root', str(root)])
        return code, err.getvalue()


class UiRulesGuardTest(unittest.TestCase):
    def test_new_banned_widget_fails_with_the_fix(self):
        code, err = run('final w = ListTile(title: x);\n')
        self.assertEqual(code, 1)
        self.assertIn('a.dart:1: banned-ListTile: use PrismRow', err)

    def test_baselined_hit_passes_but_one_more_fails(self):
        base = {'banned-ListTile': {'lib/features/a/views/a.dart': 1}}
        self.assertEqual(run('final w = ListTile(title: x);\n', base)[0], 0)
        self.assertEqual(run('ListTile(a);\nListTile(b);\n', base)[0], 1)

    def test_icon_button_needs_tooltip_in_its_own_call(self):
        self.assertEqual(run('IconButton(icon: i, onPressed: f);\n')[0], 1)
        self.assertEqual(run('IconButton(\n  icon: Icon(Icons.add),\n  tooltip: "Add",\n  onPressed: f,\n);\n')[0], 0)
        # A tooltip on a later widget must not count.
        self.assertEqual(run('IconButton(icon: i);\nTooltip(tooltip: "x");\n')[0], 1)

    def test_colors_transparent_passes_other_colours_fail(self):
        self.assertEqual(run('final c = Colors.transparent;\n')[0], 0)
        self.assertEqual(run('final c = Colors.red;\n')[0], 1)
        self.assertEqual(run('final c = Color(0xFF000000);\n')[0], 1)

    def test_ease_in_only_exact_and_thin_weights(self):
        self.assertEqual(run('final c = Curves.easeInOut;\n', path='lib/core/x.dart')[0], 0)
        self.assertEqual(run('final c = Curves.easeIn;\n', path='lib/core/x.dart')[0], 1)
        self.assertEqual(run('final w = FontWeight.w400;\n')[0], 1)
        self.assertEqual(run('final w = FontWeight.w500;\n')[0], 0)

    def test_comments_and_generated_files_are_skipped(self):
        self.assertEqual(run('// ListTile(x)\n')[0], 0)
        self.assertEqual(run('ListTile(x);\n', path='lib/features/a/a.g.dart')[0], 0)


if __name__ == '__main__':
    unittest.main()
