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
        for scanned in ('lib/features', 'lib/core/widgets'):
            (root / scanned).mkdir(parents=True)
        file = root / path
        file.parent.mkdir(parents=True, exist_ok=True)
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

    def test_every_line_rule_still_finds_its_own_match(self):
        samples = {**{f'banned-{name}': f'{name}(x);' for name in ui_rules_guard.BANNED}, 'curves-ease-in': 'Curves.easeIn;',
                   'font-weight-thin': 'FontWeight.w300;', 'raw-colour': 'Color(0xFF000000);'}
        self.assertEqual(samples.keys(), ui_rules_guard.LINE_RULES.keys())
        self.assertEqual(samples.keys(), ui_rules_guard.KEYWORDS.keys())
        for rule, source in samples.items():
            with self.subTest(rule=rule):
                self.assertIn(f'a.dart:2: {rule}:', run(f'// first line\n{source}\n')[1])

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


    def test_type_arguments_do_not_hide_a_banned_call(self):
        self.assertEqual(run('showModalBottomSheet<void>(context: c, builder: b);\n')[0], 1)
        self.assertEqual(run('final ok = await showDialog<bool>(context: c, builder: b);\n')[0], 1)
        self.assertEqual(run('final w = SwitchListTile(value: v);\n')[0], 0)

    def test_a_url_in_a_string_does_not_hide_the_rest_of_the_line(self):
        self.assertEqual(run("Image.network('https://x.test/a.png', color: Colors.red);\n")[0], 1)
        self.assertEqual(run("final s = 'Colors.red'; // Colors.blue\n")[0], 0)

    def test_named_icon_button_constructors_need_a_tooltip(self):
        self.assertEqual(run('IconButton.filled(icon: i, onPressed: f);\n')[0], 1)
        self.assertEqual(run('IconButton.filled(icon: i, tooltip: t);\nIconButton.styleFrom(padding: p);\n')[0], 0)

    def test_a_missing_scanned_directory_fails_instead_of_passing_empty(self):
        with tempfile.TemporaryDirectory() as tmp:
            err = io.StringIO()
            with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(ui_rules_guard.main(['guard', '--root', tmp]), 1)
            self.assertIn('scans nothing in lib, lib/core/widgets, lib/features', err.getvalue())


if __name__ == '__main__':
    unittest.main()
