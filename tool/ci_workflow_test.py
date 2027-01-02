"""Exercise CI selection, aggregation, and the actual Make test commands."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from tool.release_workflows_test import scheduled, workflow, yaml_data


ROOT = Path(__file__).resolve().parents[1]


def matches(path, patterns):
    def glob(pattern):
        expression = re.escape(pattern).replace(r'\*\*/', '(?:.*/)?').replace(r'\*\*', '.*')
        return re.fullmatch(expression.replace(r'\*', '[^/]*'), path) is not None

    return (any(glob(pattern) for pattern in patterns if not pattern.startswith('!'))
            and not any(glob(pattern[1:]) for pattern in patterns if pattern.startswith('!')))


class CiWorkflowTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ci = workflow('ci.yml')
        cls.jobs = cls.ci['jobs']
        cls.filters = yaml_data(cls.jobs['changes']['steps'][0]['with']['filters'])

    def outputs(self, path, pubspec_native='false'):
        result = {name: str(matches(path, patterns)).lower() for name, patterns in self.filters.items()}
        result['pubspec_native'] = pubspec_native
        return result

    def test_non_app_changes_do_not_schedule_flutter_suite(self):
        for path in ('docs/development/example.md', 'web/app/page.tsx', 'functions/src/index.ts',
                     'firestore.rules', 'metadata/en-US/full_description.txt'):
            with self.subTest(path=path):
                self.assertFalse(scheduled(self.jobs['flutter_tests'], self.outputs(path)))
        for path in ('lib/main.dart', 'lib/core/router/app_router.dart', 'test/core/example_test.dart',
                     'pubspec.lock', '.github/workflows/ci.yml'):
            with self.subTest(path=path):
                self.assertTrue(scheduled(self.jobs['flutter_tests'], self.outputs(path)))

    def test_native_package_changes_only_schedule_the_affected_platform(self):
        cases = {
            'packages/cloud_functions/android/src/Plugin.kt': (True, False),
            'packages/cloud_functions/ios/Sources/Plugin.swift': (False, True),
            'packages/cloud_functions/native_tests/NativeSwiftCheck.swift': (False, True),
            'packages/cloud_functions/lib/cloud_functions.dart': (False, False),
            'packages/cloud_functions/README.md': (False, False),
            'android/README.md': (False, False),
            'test/fixtures/streak_rule_cases.csv': (True, False),
            'ios/README.md': (False, False),
            'packages/cloud_functions/pubspec.yaml': (True, True),
            'pigeons/cloud_functions.dart': (True, True),
            'pubspec.yaml': (False, False),
            'pubspec.lock': (True, True),
        }
        for path, expected in cases.items():
            with self.subTest(path=path):
                outputs = self.outputs(path)
                self.assertEqual(tuple(scheduled(self.jobs[name], outputs) for name in ('android', 'ios')), expected)
        for pubspec_native, expected in (('true', (True, True)), ('false', (False, False))):
            with self.subTest(pubspec_native=pubspec_native):
                outputs = self.outputs('pubspec.yaml', pubspec_native=pubspec_native)
                self.assertEqual(tuple(scheduled(self.jobs[name], outputs) for name in ('android', 'ios')), expected)

    def test_pubspec_native_check_only_skips_version_line_edits(self):
        if shutil.which('jq') is None:
            self.skipTest('jq is not installed')
        step = next(step for step in self.jobs['changes']['steps'] if step.get('id') == 'pubspec')
        self.assertEqual(self.jobs['changes']['outputs']['pubspec_native'], '${{ steps.pubspec.outputs.native }}')
        self.assertNotIn('${{', step['run'])
        cases = (
            ('version_only', [[{'filename': 'pubspec.yaml',
                                'patch': '@@ -12,7 +12,7 @@\n-version: 3.44.0+390\n+version: 3.44.0+391\n'}]],
             0, 'native=false'),
            ('other_file_only', [[{'filename': 'CHANGELOG.md', 'patch': '@@ -1 +1 @@\n+notes\n'}]],
             0, 'native=false'),
            ('multi_page_version_only',
             [[{'filename': 'CHANGELOG.md', 'patch': '@@ -1 +1 @@\n+notes\n'}],
              [{'filename': 'pubspec.yaml',
                'patch': '@@ -12,7 +12,7 @@\n-version: 3.44.0+390\n+version: 3.44.0+391\n'}]],
             0, 'native=false'),
            ('multi_page_config_edit',
             [[{'filename': 'CHANGELOG.md', 'patch': '@@ -1 +1 @@\n+notes\n'}],
              [{'filename': 'pubspec.yaml',
                'patch': '@@ -134,3 +134,2 @@\n-  enable-swift-package-manager: false\n'}]],
             0, 'native=true'),
            ('config_edit', [[{'filename': 'pubspec.yaml',
                               'patch': '@@ -134,3 +134,2 @@\n-  enable-swift-package-manager: false\n'}]],
             0, 'native=true'),
            ('mixed_version_and_dep', [[{'filename': 'pubspec.yaml',
                                         'patch': '@@ -1 +1 @@\n-version: 1.0.0+1\n+version: 1.0.0+2\n+  foo: ^1.0.0\n'}]],
             0, 'native=true'),
            ('missing_patch', [[{'filename': 'pubspec.yaml'}]],
             0, 'native=true'),
            ('empty_patch', [[{'filename': 'pubspec.yaml', 'patch': ''}]],
             0, 'native=true'),
            ('renamed_away', [[{'filename': 'pubspec.bak', 'previous_filename': 'pubspec.yaml',
                                'patch': '@@ -1 +1 @@\n-version: 1.0.0+1\n+version: 1.0.0+2\n'}]],
             0, 'native=true'),
            ('api_failure', [[]], 1, 'native=true'),
            ('empty_output', None, 0, 'native=true'),
        )
        for name, pages, exit_code, expected in cases:
            with self.subTest(case=name), tempfile.TemporaryDirectory() as directory:
                work = Path(directory)
                gh = work / 'gh'
                gh.write_text('''#!/usr/bin/env python3
import json, os, subprocess, sys
code = int(os.environ['FAKE_CODE'])
payload = os.environ['FAKE_PAYLOAD']
if payload == 'EMPTY':
    sys.exit(code)
jq_filter = sys.argv[sys.argv.index('--jq') + 1]
for page in json.loads(payload):
    result = subprocess.run(['jq', jq_filter], input=json.dumps(page), text=True, check=True)
    if result.returncode != 0:
        sys.exit(result.returncode)
sys.exit(code)
''')
                gh.chmod(0o755)
                output_file = work / 'github_output'
                output_file.write_text('')
                env = {
                    **os.environ,
                    'PATH': str(work) + os.pathsep + os.environ['PATH'],
                    'GITHUB_OUTPUT': str(output_file),
                    'FILES': 'repos/owner/repo/pulls/1/files?per_page=100',
                    'FAKE_CODE': str(exit_code),
                    'FAKE_PAYLOAD': 'EMPTY' if pages is None else json.dumps(pages),
                }
                completed = subprocess.run(['bash', '-eo', 'pipefail', '-c', step['run']],
                                           env=env, capture_output=True, text=True)
                self.assertEqual(completed.returncode, 0, completed.stdout + completed.stderr)
                self.assertEqual(output_file.read_text().strip(), expected)

    def test_notification_contract_has_one_owner_for_mixed_and_backend_only_changes(self):
        for path, expected in (('functions/src/notifications.ts', True),
                               ('lib/core/startup/notification_channels.dart', False),
                               ('.github/workflows/ci.yml', False)):
            with self.subTest(path=path):
                self.assertEqual(scheduled(self.jobs['notification_contract'], self.outputs(path)), expected)
        mixed = self.outputs('functions/src/notifications.ts')
        mixed['flutter'] = 'true'
        self.assertFalse(scheduled(self.jobs['notification_contract'], mixed))
        gate = next(step for step in self.jobs['flutter']['steps'] if step.get('name') == 'Run static CI gate')
        match = re.search(r'STATIC_EXTRA=\$\{\{\s*(.+?)\s*\}\}', gate['run'])
        self.assertIsNotNone(match)
        for contract, wf, expected in (
            ('false', 'false', ''),
            ('true', 'false', 'notification-contract-fixture-test'),
            ('false', 'true', 'notification-contract-fixture-test'),
            ('true', 'true', 'notification-contract-fixture-test'),
        ):
            with self.subTest(notification_contract=contract, workflow=wf):
                script = (f"const needs = {{changes: {{outputs: {{notification_contract: {json.dumps(contract)}, "
                          f"workflow: {json.dumps(wf)}}}}}}};\n"
                          f"process.stdout.write(String({match.group(1)}));")
                result = subprocess.run(['node', '-e', script], capture_output=True, text=True, check=True)
                self.assertEqual(result.stdout, expected)

    def test_every_shard_is_aggregated_and_a_failed_or_cancelled_shard_blocks_ci(self):
        matrix = self.jobs['flutter_tests']['strategy']
        self.assertFalse(matrix['fail-fast'])
        command = next(step['run'] for step in self.jobs['flutter_tests']['steps']
                       if step.get('name') == 'Run test shard')
        tokens = command.replace('${{ matrix.shard }}', 'SHARD').split()
        self.assertIn('TEST_SHARD_INDEX=SHARD', tokens)
        totals = [int(match[1]) for token in tokens if (match := re.fullmatch(r'TEST_TOTAL_SHARDS=(\d+)', token))]
        self.assertEqual(len(totals), 1, command)
        total = totals[0]
        self.assertEqual(matrix['matrix']['shard'], list(range(total)))
        for shard in (0, 1):
            dry_run = command.replace('${{ matrix.shard }}', str(shard)).replace('make ', 'make -s -n ', 1)
            completed = subprocess.run(['bash', '-e', '-c', dry_run], cwd=ROOT, capture_output=True, text=True)
            self.assertEqual(completed.returncode, 0, completed.stdout + completed.stderr)
            self.assertIn(f'--total-shards={total} --shard-index={shard}', completed.stdout)
            self.assertIn(f'if [ "{shard}" = 0 ]; then', completed.stdout)
            self.assertIn('--dart-define=dart.vm.product=true', completed.stdout)
        aggregate = self.jobs['ci']
        self.assertIn('flutter_tests', aggregate['needs'])
        step = aggregate['steps'][0]
        self.assertIn('needs.flutter_tests.result', step['env']['RESULTS'])
        for result, expected in (('success', 0), ('failure', 1), ('cancelled', 1)):
            command = step['run'].replace('${{ needs.changes.result }}', 'success')
            completed = subprocess.run(['bash', '-e', '-c', command], capture_output=True, text=True,
                                       env={**os.environ, 'RESULTS': f'success skipped {result} skipped'})
            self.assertEqual(completed.returncode, expected, completed.stdout + completed.stderr)

    def test_arm_flutter_setup_isolates_caches_and_keeps_shards_restore_only(self):
        action = yaml_data((ROOT / '.github/actions/setup-flutter/action.yml').read_text())
        steps = action['runs']['steps']
        self.assertEqual(self.jobs['flutter_tests']['runs-on'], 'ubuntu-24.04-arm')
        shard_setup = next(step for step in self.jobs['flutter_tests']['steps']
                           if step.get('uses') == './.github/actions/setup-flutter')
        self.assertEqual(str(shard_setup.get('with', {}).get('save-cache')).lower(), 'false')

        warm = self.jobs['flutter_cache_base']
        self.assertEqual(warm['strategy']['matrix']['runner'], ['ubuntu-latest', 'ubuntu-24.04-arm'])
        warm_setup = next(step for step in warm['steps']
                          if step.get('uses') == './.github/actions/setup-flutter')
        self.assertNotEqual(str(warm_setup.get('with', {}).get('save-cache', 'true')).lower(), 'false')

        guard = next((step for step in steps if step.get('name') == 'Check supported runner'), None)
        self.assertIsNotNone(guard)
        self.assertIn("runner.os != 'Linux'", guard['if'])
        self.assertIn("runner.arch != 'X64'", guard['if'])
        self.assertIn("runner.arch != 'ARM64'", guard['if'])

        x64 = next(step for step in steps if step.get('uses', '').startswith('subosito/flutter-action@'))
        by_id = {step['id']: step for step in steps if 'id' in step}
        for write_id, read_id in (('sdk', 'sdk-restore'), ('pub', 'pub-restore')):
            self.assertIn(write_id, by_id)
            self.assertIn(read_id, by_id)
            writer, reader = by_id[write_id], by_id[read_id]
            self.assertTrue(writer['uses'].startswith('actions/cache@'))
            self.assertTrue(reader['uses'].startswith('actions/cache/restore@'))
            self.assertEqual(writer['with'], reader['with'])
            self.assertNotIn('restore-keys', writer['with'])
            self.assertIn("runner.arch == 'ARM64'", writer['if'])
            self.assertIn("inputs.save-cache == 'true'", writer['if'])
            self.assertIn("runner.arch == 'ARM64'", reader['if'])
            self.assertIn("inputs.save-cache != 'true'", reader['if'])
        self.assertNotEqual(x64['with']['cache-key'], by_id['sdk']['with']['key'])
        self.assertIn('arm64', by_id['sdk']['with']['key'])
        self.assertNotIn('arm64', x64['with']['cache-key'])

        install = next(step for step in steps if step.get('name') == 'Install Flutter on Arm')
        self.assertIn('steps.sdk.outputs.cache-hit', install['env']['CACHED'])
        self.assertIn('steps.sdk-restore.outputs.cache-hit', install['env']['CACHED'])

    def test_arm_flutter_install_script_handles_miss_hit_and_failed_clone(self):
        action = yaml_data((ROOT / '.github/actions/setup-flutter/action.yml').read_text())
        script = next(step['run'] for step in action['runs']['steps']
                      if step.get('name') == 'Install Flutter on Arm')

        def run_install(version, cached, fail_clone=False):
            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                home = root / 'home'
                bins = root / 'bin'
                home.mkdir()
                bins.mkdir()
                (home / 'flutter-sdk').mkdir()
                (home / 'flutter-sdk/stale').write_text('old')
                log = root / 'log.jsonl'
                gh_path = root / 'github_path'
                gh_env = root / 'github_env'
                gh_path.write_text('')
                gh_env.write_text('')
                git = bins / 'git'
                git.write_text('''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
with open(os.environ['LOG'], 'a') as out:
    out.write(json.dumps({'cmd': 'git', 'argv': sys.argv[1:]}) + '\\n')
dest = Path(sys.argv[-1])
dest.mkdir(parents=True, exist_ok=True)
if os.environ['FAIL_CLONE'] == '1':
    (dest / 'partial').write_text('broken')
    sys.exit(128)
(dest / 'bin/cache/downloads').mkdir(parents=True, exist_ok=True)
(dest / 'bin/cache/downloads/tmp.zip').write_text('archive')
flutter = dest / 'bin/flutter'
flutter.write_text("""#!/usr/bin/env python3
import json, os, sys
with open(os.environ['LOG'], 'a') as out:
    out.write(json.dumps({'cmd': 'flutter', 'argv': sys.argv[1:], 'pub_cache': os.environ.get('PUB_CACHE')}) + '\\\\n')
""")
flutter.chmod(0o755)
''')
                git.chmod(0o755)
                env = {
                    'PATH': f'{bins}:{os.environ["PATH"]}',
                    'HOME': str(home),
                    'VERSION': version,
                    'CACHED': cached,
                    'GITHUB_PATH': str(gh_path),
                    'GITHUB_ENV': str(gh_env),
                    'LOG': str(log),
                    'FAIL_CLONE': '1' if fail_clone else '0',
                }
                result = subprocess.run(['bash', '-e', '-o', 'pipefail', '-c', script],
                                        capture_output=True, text=True, env=env)
                calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
                return (result, calls, gh_path.read_text().splitlines(), gh_env.read_text().splitlines(),
                        (home / 'flutter-sdk/bin/cache/downloads').exists(),
                        (home / 'flutter-sdk/stale').exists())

        res, calls, paths, envs, downloads_left, stale_left = run_install('3.47.8', '')
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertEqual(calls[0]['cmd'], 'git')
        self.assertEqual(calls[0]['argv'][:6], ['clone', '--quiet', '--depth', '1', '--branch', '3.47.8'])
        self.assertEqual(calls[1]['cmd'], 'flutter')
        self.assertEqual(calls[1]['argv'], ['precache', '--linux', '--no-android', '--no-ios', '--no-web'])
        self.assertTrue(calls[1]['pub_cache'].endswith('/.pub-cache'))
        self.assertFalse(downloads_left)
        self.assertFalse(stale_left)
        self.assertEqual(len(paths), 1)
        self.assertTrue(paths[0].endswith('/flutter-sdk/bin'))
        self.assertTrue(any(line.startswith('FLUTTER_ROOT=') and line.endswith('/flutter-sdk') for line in envs))
        self.assertTrue(any(line.startswith('PUB_CACHE=') and line.endswith('/.pub-cache') for line in envs))

        res, calls, paths, envs, _, _ = run_install('3.47.8', 'true')
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertEqual(calls, [])
        self.assertEqual(len(paths), 1)
        self.assertEqual(len(envs), 2)

        for bad_version in ('', 'null'):
            with self.subTest(version=bad_version):
                res, calls, paths, envs, _, _ = run_install(bad_version, '')
                self.assertNotEqual(res.returncode, 0)
                self.assertEqual(calls, [])
                self.assertEqual(paths, [])
                self.assertEqual(envs, [])

        res, calls, paths, envs, _, _ = run_install('9.99.9', '', fail_clone=True)
        self.assertEqual(res.returncode, 128)
        self.assertEqual([call['cmd'] for call in calls], ['git'])
        self.assertEqual(paths, [])
        self.assertEqual(envs, [])

    def test_every_functions_part_runs_its_steps_and_the_test_shards_cover_the_suite(self):
        job = self.jobs['functions']
        self.assertFalse(job['strategy']['fail-fast'])
        parts = job['strategy']['matrix']['part']
        shards = [part.removeprefix('tests ') for part in parts if part.startswith('tests ')]
        self.assertGreaterEqual(len(shards), 2)
        self.assertEqual(shards, [f'{index + 1}/{len(shards)}' for index in range(len(shards))])
        others = [part for part in parts if not part.startswith('tests ')]
        steps = job['steps']
        names = [step.get('name') for step in steps]
        build_step = next(step for step in steps if step.get('name') == 'Install and build')
        self.assertNotIn('if', build_step)
        self.assertIn('npm ci', build_step['run'])
        self.assertIn('npm run build', build_step['run'])
        gated = [step for step in steps if 'if' in step]
        for step in gated:
            self.assertLess(names.index('Install and build'), names.index(step['name']))
            self.assertIn(step['if'], ["startsWith(matrix.part, 'tests ')"] +
                          [f"matrix.part == '{part}'" for part in others], step['name'])
        for part in parts:
            expected_if = "startsWith(matrix.part, 'tests ')" if part.startswith('tests ') else f"matrix.part == '{part}'"
            self.assertTrue(any(step['if'] == expected_if for step in gated),
                            f'matrix part {part!r} runs no gated steps')
        for command, expected_if in (
            ('--test-shard="${PART#tests }" lib/__tests__/*.test.js', "startsWith(matrix.part, 'tests ')"),
            ('npm run lint', "matrix.part == 'lint and emulator'"),
            ('emulators:exec', "matrix.part == 'lint and emulator'"),
        ):
            self.assertEqual([step.get('if') for step in steps if command in step.get('run', '')],
                             [expected_if], command)
        self.assertIn('functions', self.jobs['ci']['needs'])
        self.assertIn('needs.functions.result', self.jobs['ci']['steps'][0]['env']['RESULTS'])

    def test_functions_shards_run_every_test_file_once_and_fail_on_errors(self):
        if shutil.which('node') is None:
            self.skipTest('node is not installed')
        job = self.jobs['functions']
        test_step = next(step for step in job['steps'] if step.get('name') == 'Test')
        self.assertEqual(test_step['env']['PART'], '${{ matrix.part }}')
        shard_parts = [part for part in job['strategy']['matrix']['part'] if part.startswith('tests ')]
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            tests_dir = work / 'lib/__tests__'
            tests_dir.mkdir(parents=True)
            log = work / 'ran.log'
            expected = [f'case_{i}' for i in range(5)]
            for name in expected:
                (tests_dir / f'{name}.test.js').write_text(
                    "const fs = require('node:fs');\n"
                    "const test = require('node:test');\n"
                    f"test({json.dumps(name)}, () => {{ fs.appendFileSync(process.env.RAN_LOG, {json.dumps(name + chr(10))}); }});\n")
            seen = []
            for part in shard_parts:
                before = len(log.read_text().splitlines()) if log.exists() else 0
                result = subprocess.run(['bash', '-e', '-c', test_step['run']], cwd=work,
                                        env={**os.environ, 'PART': part, 'RAN_LOG': str(log)},
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                after = log.read_text().splitlines()
                self.assertGreater(len(after), before, f'{part} ran zero tests')
                seen.extend(after[before:])
            self.assertEqual(sorted(seen), expected)
            (tests_dir / 'case_0.test.js').write_text(
                "const test = require('node:test');\n"
                "test('boom', () => { throw new Error('expected failure'); });\n")
            statuses = [
                subprocess.run(['bash', '-e', '-c', test_step['run']], cwd=work,
                               env={**os.environ, 'PART': part, 'RAN_LOG': str(log)},
                               capture_output=True, text=True).returncode
                for part in shard_parts
            ]
            self.assertEqual(sum(code != 0 for code in statuses), 1)

    def test_native_cache_reader_and_master_writer_use_the_same_key_and_paths(self):
        reader = next(step for step in self.jobs['android']['steps']
                      if step.get('name') == 'Restore Gradle')
        writer = next(step for step in self.jobs['android_cache_base']['steps']
                      if step.get('name') == 'Save Gradle')
        lookup = next(step for step in self.jobs['android_cache_base']['steps'] if step.get('id') == 'cached')
        self.assertEqual(reader['with']['key'], lookup['with']['key'])
        self.assertEqual(reader['with']['path'], writer['with']['path'])
        self.assertEqual(writer['with']['key'], '${{ steps.cached.outputs.cache-primary-key }}')
        size_reader = next(step for step in workflow('app_size.yml')['jobs']['app_size']['steps']
                           if step.get('name') == 'Cache Gradle')
        self.assertEqual(size_reader['with'], reader['with'])
        self.assertNotIn('app_size_base', self.jobs)

    def test_lite_flutter_sdk_action_prunes_safely_and_shares_keys_with_workflows(self):
        action = yaml_data((ROOT / '.github/actions/setup-flutter/action.yml').read_text())
        self.assertEqual(action['runs']['using'], 'composite')
        steps = action['runs']['steps']
        for step in steps:
            if 'run' in step:
                self.assertIn('shell', step, step.get('name'))
        setup = next(step for step in steps if step.get('uses', '').startswith('subosito/flutter-action@'))
        self.assertTrue(setup['with']['cache'])
        self.assertEqual(setup['with']['cache-key'], 'flutter-lite-v1-${{ runner.os }}-${{ steps.fvm.outputs.version }}')
        self.assertEqual(setup['with']['pub-cache-key'], "flutter-pub-${{ runner.os }}-${{ hashFiles('pubspec.lock') }}")

        prune = next(step for step in steps if step.get('name') == 'Drop unused SDK parts')
        unset = subprocess.run(['bash', '-eo', 'pipefail', '-c', prune['run']], capture_output=True, text=True,
                               env={key: value for key, value in os.environ.items() if key != 'FLUTTER_ROOT'})
        self.assertNotEqual(unset.returncode, 0)
        with tempfile.TemporaryDirectory() as directory:
            sdk = Path(directory)
            for rel in ('bin/cache/artifacts/engine/android-arm64-profile/gen_snapshot',
                        'bin/cache/artifacts/engine/common/flutter_patched_sdk',
                        'bin/cache/flutter_web_sdk/kernel',
                        'bin/cache/downloads/archive.zip',
                        'bin/cache/dart-sdk/bin/dart'):
                path = sdk / rel
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('x')
            pruned = subprocess.run(['bash', '-eo', 'pipefail', '-c', prune['run']], capture_output=True, text=True,
                                    env={**os.environ, 'FLUTTER_ROOT': str(sdk)})
            self.assertEqual(pruned.returncode, 0, pruned.stdout + pruned.stderr)
            self.assertFalse((sdk / 'bin/cache/artifacts/engine/android-arm64-profile').exists())
            self.assertFalse((sdk / 'bin/cache/flutter_web_sdk').exists())
            self.assertFalse((sdk / 'bin/cache/downloads').exists())
            self.assertTrue((sdk / 'bin/cache/artifacts/engine/common/flutter_patched_sdk').exists())
            self.assertTrue((sdk / 'bin/cache/dart-sdk/bin/dart').exists())

        for name in ('flutter', 'flutter_tests', 'notification_contract', 'android',
                     'flutter_cache_base', 'android_cache_base'):
            self.assertTrue(any(step.get('uses') == './.github/actions/setup-flutter'
                                for step in self.jobs[name]['steps']), name)

        warmer = self.jobs['flutter_cache_base']
        self.assertEqual(warmer['if'], "github.event_name == 'push'")
        self.assertTrue(any('make get CI=true' in step.get('run', '') for step in warmer['steps']))
        self.assertEqual(self.jobs['android_cache_base']['needs'], 'flutter_cache_base')
        self.assertEqual(self.jobs['android_cache_base']['if'],
                         "${{ !cancelled() && github.event_name == 'push' }}")
        for name in ('android', 'android_cache_base'):
            build = next(step['run'] for step in self.jobs[name]['steps']
                         if 'make native-android-check' in step.get('run', ''))
            self.assertEqual(build.strip().splitlines()[-1], prune['run'].strip(), name)
        android_setup = next(step for step in self.jobs['android_cache_base']['steps']
                             if step.get('uses') == './.github/actions/setup-flutter')
        self.assertEqual(android_setup['if'], "steps.cached.outputs.cache-hit != 'true'")

        triggers = self.ci.get('on', self.ci.get('true'))
        self.assertIn('.github/actions/**', triggers['push']['paths'])
        self.assertTrue(scheduled(self.jobs['flutter'], self.outputs('.github/actions/setup-flutter/action.yml')))
        self.assertTrue(scheduled(self.jobs['android'], self.outputs('.github/actions/setup-flutter/action.yml')))

        app_size_steps = workflow('app_size.yml')['jobs']['app_size']['steps']
        for step_name, output_name in (('Setup base Flutter', 'base_fvm'), ('Setup head Flutter', 'head_fvm')):
            step = next(step for step in app_size_steps if step.get('name') == step_name)
            self.assertEqual(step['with']['cache-key'],
                             f'flutter-lite-v1-${{{{ runner.os }}}}-${{{{ steps.{output_name}.outputs.version }}}}')
            self.assertEqual(step['with']['pub-cache-key'], setup['with']['pub-cache-key'])

    def test_caches_stay_small_enough_to_survive_until_the_next_run(self):
        # GitHub evicts caches above 10 GB. All of ~/.gradle/caches was 4 GB and was gone within an hour.
        paths = next(step for step in self.jobs['android_cache_base']['steps']
                     if step.get('name') == 'Save Gradle')['with']['path'].split()
        self.assertNotIn('~/.gradle/caches', paths)
        macos_flutter_jobs = (
            ('ci.yml', 'ios', self.jobs['ios']),
            ('ci.yml', 'ios_cache_base', self.jobs['ios_cache_base']),
            ('testflight.yml', 'build-and-upload', workflow('testflight.yml')['jobs']['build-and-upload']),
            ('shorebird_patch.yml', 'patch', workflow('shorebird_patch.yml')['jobs']['patch']),
        )
        for file_name, job_name, job in macos_flutter_jobs:
            with self.subTest(workflow=file_name, job=job_name):
                setup = next(step for step in job['steps'] if 'flutter-action' in step.get('uses', ''))
                self.assertIs(setup['with'].get('cache', False), False)
                self.assertNotIn('cache-key', setup['with'])
                self.assertNotIn('pub-cache-key', setup['with'])

    def test_the_build_cache_knows_the_fixture_that_an_android_test_reads(self):
        self.assertIn("inputs.file(rootProject.file('../test/fixtures/streak_rule_cases.csv'))",
                      (ROOT / 'android/app/build.gradle').read_text())

    def test_unknown_change_outputs_fail_instead_of_silently_skipping_jobs(self):
        for operator in ('==', '!='):
            job = {'if': f"needs.changes.outputs.fluttre {operator} 'true'"}
            with self.subTest(operator=operator), self.assertRaises(KeyError):
                scheduled(job, {'flutter': 'true'})

    def test_web_uses_the_installed_browser_and_keeps_e2e_and_full_typechecking(self):
        job = self.jobs['web']
        self.assertEqual(job['env']['PLAYWRIGHT_CHROMIUM_CHANNEL'], 'chrome')
        commands = '\n'.join(step.get('run', '') for step in job['steps'])
        self.assertIn('npm run test:e2e', commands)
        self.assertIn('npm run build', commands)
        self.assertNotIn('playwright install', commands)
        self.assertIn('tsc --noEmit', commands)
        self.assertNotIn('ignoreBuildErrors', (ROOT / 'web/next.config.ts').read_text())

    def test_web_type_errors_fail_the_ci_step(self):
        step = next(step for step in self.jobs['web']['steps']
                    if step.get('name') == 'Typecheck all TypeScript')
        with tempfile.TemporaryDirectory() as directory:
            npx = Path(directory) / 'npx'
            npx.write_text('''#!/usr/bin/env python3
import sys
if sys.argv[1:] == ['tsc', '--noEmit']:
    print('TS2322: invalid types in a Playwright spec', file=sys.stderr)
    sys.exit(2)
sys.exit('Unexpected typecheck command')
''')
            npx.chmod(0o755)
            result = subprocess.run(['bash', '-e', '-c', step['run']], cwd=directory,
                                    env={**os.environ, 'PATH': directory + os.pathsep + os.environ['PATH']},
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertIn('TS2322: invalid types in a Playwright spec', result.stderr)


class MakeTestCommandsTest(unittest.TestCase):
    def test_analytics_checks_refresh_dependencies_before_using_packages(self):
        for target in ('analytics-schema-check', 'analytics-check'):
            for fail_get in (False, True):
                with self.subTest(target=target, fail_get=fail_get), tempfile.TemporaryDirectory() as directory:
                    work = Path(directory)
                    (work / 'Makefile').symlink_to(ROOT / 'Makefile')
                    (work / 'tool').mkdir()
                    guard = work / 'tool/analytics_raw_usage_guard.sh'
                    guard.write_text('#!/bin/sh\nexit 0\n')
                    guard.chmod(0o755)
                    compiler = work / 'compiler'
                    compiler.write_text('''#!/usr/bin/env python3
import os, sys
from pathlib import Path
args = sys.argv[1:]
if args == ['pub', 'get']:
    if os.environ['FAIL_GET'] == '1':
        sys.exit(23)
    Path('packages-current').touch()
elif args[:1] in (['run'], ['test']):
    if not Path('packages-current').exists():
        sys.exit('Cannot resolve packages from stale configuration')
    Path('generated' if args[0] == 'run' else 'tested').touch()
elif args[:1] != ['format']:
    sys.exit('Unexpected compiler command')
''')
                    compiler.chmod(0o755)
                    git = work / 'git'
                    git.write_text('#!/bin/sh\nexit 0\n')
                    git.chmod(0o755)
                    result = subprocess.run(
                        ['make', '-s', target, 'CI=true', f'FLUTTER={compiler}', f'DART={compiler}'],
                        cwd=work, capture_output=True, text=True,
                        env={**os.environ, 'PATH': str(work) + os.pathsep + os.environ['PATH'],
                             'FAIL_GET': str(int(fail_get))})
                    if fail_get:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertFalse((work / 'generated').exists())
                        self.assertFalse((work / 'tested').exists())
                    else:
                        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                        self.assertTrue((work / 'generated').exists())
                        self.assertEqual((work / 'tested').exists(), target == 'analytics-check')

    def run_make(self, target, index=None, fail=False, dry_run=False, total=2):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / 'test').mkdir()
            for name in ('a_test.dart', 'b_test.dart', 'c_test.dart', 'nested/d_test.dart', 'support.dart'):
                path = work / 'test' / name
                path.parent.mkdir(exist_ok=True)
                path.touch()
            (work / 'tool').symlink_to(ROOT / 'tool', target_is_directory=True)
            (work / 'Makefile').symlink_to(ROOT / 'Makefile')
            flutter = work / 'flutter'
            flutter.write_text('''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
with open(os.environ['CAPTURE'], 'a') as output:
    output.write(json.dumps([Path(sys.argv[0]).name] + sys.argv[1:]) + '\\n')
if os.environ.get('FAIL_SUITE') == '1' and 'test' in sys.argv:
    sys.exit(23)
''')
            flutter.chmod(0o755)
            dartgo = work / 'dartgo-stub'
            dartgo.symlink_to(flutter)
            capture = work / 'commands.jsonl'
            command = ['make', '-s', target, 'CI=true', f'DARTGO={dartgo}', 'TEST_FLAGS=--concurrency=2']
            if dry_run:
                command.append('-n')
            if index is not None:
                command += [f'TEST_SHARD_INDEX={index}', f'TEST_TOTAL_SHARDS={total}']
            completed = subprocess.run(command, cwd=work, capture_output=True, text=True,
                                       env={**os.environ, 'PATH': str(work) + os.pathsep + os.environ['PATH'],
                                            'CAPTURE': str(capture), 'FAIL_SUITE': str(int(fail))})
            return completed, [json.loads(line) for line in capture.read_text().splitlines()] if capture.exists() else []

    def test_shards_partition_the_suite_and_run_product_mode_checks_only_once(self):
        for index in (0, 1):
            with self.subTest(index=index):
                result, commands = self.run_make('test-shard', index)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(commands[0], ['flutter', 'pub', 'get'])
                expected_files = (['test/a_test.dart', 'test/c_test.dart'] if index == 0
                                  else ['test/b_test.dart', 'test/nested/d_test.dart'])
                self.assertEqual(commands[1], ['dartgo-stub', 'test', '--no-pub', '--concurrency=2'] + expected_files)
                release = commands[2:]
                self.assertEqual(len(release), 1 if index == 0 else 0)
                if release:
                    self.assertEqual(release[0], ['flutter', 'test', '--no-pub', '--concurrency=2',
                        '--dart-define=dart.vm.product=true', '--dart-define=PRISM_PERF_AUTODRIVE=true',
                        'test/core/debug/performance_probe_release_test.dart',
                        'test/core/platform/cloud_functions_perf_test.dart'])

    def test_the_static_gate_runs_writers_first_and_stays_the_same_set_locally_and_in_ci(self):
        def prerequisites(target, extra=None, env=None):
            command = ['make', '-npq', 'CI=true', target]
            if extra is not None:
                command.append(f'STATIC_EXTRA={extra}')
            run_env = {**os.environ, 'MAKEFLAGS': '', 'STATIC_EXTRA': ''} if env is None else env
            database = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, env=run_env).stdout
            return re.search(rf'^{target}:(.*)$', database, re.M)[1].split()

        writers = prerequisites('ci-static-parallel')
        readers = prerequisites('ci-static-readers')
        self.assertEqual(prerequisites('ci-static'), writers + readers)
        self.assertEqual(prerequisites('ci-static-readers', extra=''), readers)
        self.assertEqual(prerequisites('ci-static-readers', extra='notification-contract-fixture-test'),
                         readers + ['notification-contract-fixture-test'])
        self.assertEqual(writers, ['get', 'l10n-gen-check', 'analytics-schema-check'])
        self.assertEqual(prerequisites('l10n-check'), ['l10n-gen-check', 'l10n-audit-check'])
        self.assertEqual(prerequisites('find-unused-test'), ['ensure-fvm'])
        job = workflow('ci.yml')['jobs']['flutter']
        command = next(step['run'] for step in job['steps'] if step.get('name') == 'Run static CI gate')
        self.assertIn('make ci-static-parallel', command)

    def test_guard_test_clears_outer_makeflags_so_static_extra_does_not_leak_into_unit_tests(self):
        makefile = (ROOT / 'Makefile').read_text()
        guard_recipe = makefile.split('\nguard-test:\n', 1)[1].split('\n\n', 1)[0]
        self.assertRegex(guard_recipe, r'MAKEFLAGS=\s+STATIC_EXTRA=\s+python3 -m unittest')
        database = subprocess.run(
            ['make', '-npq', 'CI=true', 'ci-static-readers'], cwd=ROOT, capture_output=True, text=True,
            env={**os.environ, 'MAKEFLAGS': '-- STATIC_EXTRA=notification-contract-fixture-test'}).stdout
        self.assertIn('notification-contract-fixture-test',
                      re.search(r'^ci-static-readers:(.*)$', database, re.M)[1].split())

    def test_the_parallel_gate_fails_when_one_check_fails_and_still_runs_the_others(self):
        make = next((name for name in ('gmake', 'make') if shutil.which(name) and b'GNU Make 3' not in
                     subprocess.run([name, '--version'], capture_output=True).stdout), None)
        if make is None:
            self.skipTest('--output-sync needs GNU make 4. Hosted CI has it.')
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            # Make splits an include path at spaces, so the checkout path cannot go in the file.
            (work / 'base.mk').symlink_to(ROOT / 'Makefile')
            (work / 'Makefile').write_text('include base.mk\n'
                                          'bad: ; @echo bad ran; exit 3\ngood: slow ; @echo good ran\nslow: ; @sleep 1\n')
            result = subprocess.run([make, 'ci-static-parallel', 'CI=true', 'STATIC_WRITERS=', 'STATIC_READERS=bad',
                                     'STATIC_EXTRA=good'], cwd=work, capture_output=True, text=True,
                                    env={**os.environ, 'MAKEFLAGS': ''})
            empty = subprocess.run([make, 'ci-static-parallel', 'CI=true', 'STATIC_WRITERS=', 'STATIC_READERS=good',
                                    'STATIC_EXTRA='], cwd=work, capture_output=True, text=True,
                                   env={**os.environ, 'MAKEFLAGS': ''})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('bad ran', result.stdout)
        self.assertIn('good ran', result.stdout)
        self.assertEqual(empty.returncode, 0, empty.stdout + empty.stderr)
        self.assertIn('good ran', empty.stdout)

    def test_failed_shard_fails_make_and_does_not_run_product_mode_checks(self):
        result, commands = self.run_make('test-shard', 0, fail=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(commands), 2)

    def test_invalid_or_empty_shards_fail_without_launching_the_suite(self):
        for total, index in ((0, 0), (2, -1), (2, 2), (5, 4)):
            with self.subTest(total=total, index=index):
                result, commands = self.run_make('test-shard', index, total=total)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(commands, [['flutter', 'pub', 'get']])

    def test_local_test_keeps_the_full_suite_and_product_mode_checks(self):
        result, commands = self.run_make('test')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(commands[:2], [['flutter', 'pub', 'get'], ['dartgo-stub', 'test', '--no-pub', '--concurrency=2']])
        self.assertEqual(commands[2][0], 'flutter')
        self.assertIn('--dart-define=dart.vm.product=true', commands[2])

    def test_local_test_keeps_quoted_flags_whole(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / 'test').mkdir()
            (work / 'test/a_test.dart').touch()
            (work / 'tool').symlink_to(ROOT / 'tool', target_is_directory=True)
            (work / 'Makefile').symlink_to(ROOT / 'Makefile')
            flutter = work / 'flutter'
            flutter.write_text('#!/bin/sh\nfor a; do printf "[%s]" "$a"; done; echo\n')
            flutter.chmod(0o755)
            # Local make checks that fvm exists. The CI runner has none.
            (work / 'fvm').symlink_to(flutter)
            env = {**os.environ, 'PRISM_HEAVY_LOCK': str(work / 'lock'), 'PRISM_HEAVY_MIN_FREE': '0',
                   'PATH': str(work) + os.pathsep + os.environ['PATH']}
            env.pop('CI', None)
            result = subprocess.run(['make', '-s', 'test', f'FLUTTER={flutter}', f'DARTGO={flutter}',
                                     "TEST_FLAGS=--name='foo bar'"], cwd=work, env=env, capture_output=True, text=True)
            runs = [line for line in result.stdout.splitlines() if '[test]' in line]
            self.assertEqual(len(runs), 2, result.stdout + result.stderr)
            for run in runs:
                self.assertIn('[--name=foo bar]', run)

    def test_dry_run_does_not_start_flutter_processes(self):
        result, commands = self.run_make('test', dry_run=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(commands, [])
        self.assertIn('--dart-define=dart.vm.product=true', result.stdout)
        self.assertNotIn('heavy.py', result.stdout)
        self.assertNotIn('test-run', result.stdout)

    @unittest.skipIf(os.name == 'nt', 'flock is POSIX-only')
    def test_local_dry_run_does_not_run_heavy_queue_or_block_on_lock(self):
        import fcntl
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / 'test').mkdir()
            (work / 'test/a_test.dart').touch()
            (work / 'tool').symlink_to(ROOT / 'tool', target_is_directory=True)
            (work / 'Makefile').symlink_to(ROOT / 'Makefile')
            lock_file = work / 'heavy.lock'
            with open(lock_file, 'a+') as lock:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                env = {**os.environ, 'PRISM_HEAVY_LOCK': str(lock_file), 'PRISM_HEAVY_MIN_FREE': '100'}
                env.pop('CI', None)
                env.pop('PRISM_HEAVY', None)
                result = subprocess.run(
                    ['make', '-n', 'test'], cwd=work, capture_output=True, text=True, env=env, timeout=10)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn('--dart-define=dart.vm.product=true', result.stdout)
            self.assertNotIn('waiting for', result.stderr)

    def test_gradle_reset_respects_gradle_user_home_passes_java_home_and_clears_active_version(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / 'Makefile').symlink_to(ROOT / 'Makefile')
            wrapper = work / 'android/gradle/wrapper'
            wrapper.mkdir(parents=True)
            (wrapper / 'gradle-wrapper.properties').write_text(
                'distributionUrl=https\\://services.gradle.org/distributions/gradle-9.7.0-rc-1-bin.zip\n')
            capture = work / 'gradlew.json'
            gradlew = work / 'android/gradlew'
            gradlew.write_text('''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
Path(os.environ['CAPTURE']).write_text(json.dumps({
    'argv': sys.argv[1:],
    'JAVA_HOME': os.environ.get('JAVA_HOME'),
    'GRADLE_USER_HOME': os.environ.get('GRADLE_USER_HOME'),
}))
''')
            gradlew.chmod(0o755)
            fake_home = work / 'home'
            shared_sentinel = fake_home / '.gradle/daemon/keep'
            shared_sentinel.parent.mkdir(parents=True)
            shared_sentinel.touch()
            custom_gradle = work / 'custom-gradle'
            for rel in ('caches/9.7.0-rc-1/transforms/entry', 'caches/9.7.0-rc-1/modules-2/keep',
                        'daemon/entry', 'workers/entry'):
                path = custom_gradle / rel
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
            env = {**os.environ, 'HOME': str(fake_home), 'GRADLE_USER_HOME': str(custom_gradle),
                   'CAPTURE': str(capture)}
            env.pop('JAVA_HOME', None)
            result = subprocess.run(
                ['make', '-s', 'gradle-reset', 'ANDROID_JAVA_HOME=/fake/jdk21'],
                cwd=work, capture_output=True, text=True, env=env)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            recorded = json.loads(capture.read_text())
            self.assertEqual(recorded, {
                'argv': ['--stop'],
                'JAVA_HOME': '/fake/jdk21',
                'GRADLE_USER_HOME': str(custom_gradle),
            })
            self.assertFalse((custom_gradle / 'caches/9.7.0-rc-1/transforms').exists())
            self.assertFalse((custom_gradle / 'daemon').exists())
            self.assertFalse((custom_gradle / 'workers').exists())
            self.assertTrue((custom_gradle / 'caches/9.7.0-rc-1/modules-2/keep').exists())
            self.assertTrue(shared_sentinel.exists())

            (wrapper / 'gradle-wrapper.properties').write_text('distributionUrl=https\\://example.invalid/custom.zip\n')
            bad = subprocess.run(
                ['make', '-s', 'gradle-reset', 'ANDROID_JAVA_HOME=/fake/jdk21'],
                cwd=work, capture_output=True, text=True, env=env)
            self.assertNotEqual(bad.returncode, 0)
            self.assertIn('Could not parse Gradle version', bad.stderr)


if __name__ == '__main__':
    unittest.main()
