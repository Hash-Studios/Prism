"""Runs tool/dartgo.sh with stub curl, flutter and dart commands. No network."""

import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import signal
import subprocess
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'tool/dartgo.sh'


def host_archive_name():
    system = platform.system()
    machine = platform.machine()
    mapping = {
        ('Darwin', 'arm64'): 'dartgo-darwin-arm64',
        ('Darwin', 'x86_64'): 'dartgo-darwin-amd64',
        ('Linux', 'aarch64'): 'dartgo-linux-arm64',
        ('Linux', 'x86_64'): 'dartgo-linux-amd64',
    }
    return mapping.get((system, machine))


def make_archive(directory, name, exit_code=7):
    staging = Path(directory) / 'pkg' / name
    staging.mkdir(parents=True)
    binary = staging / 'dartgo'
    binary.write_text(f'#!/bin/sh\necho "dartgo $*"\nexit {exit_code}\n')
    binary.chmod(0o755)
    archive = Path(directory) / f'{name}.tar.gz'
    with tarfile.open(archive, 'w:gz') as tar:
        tar.add(staging, arcname=name)
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    return archive, digest


@unittest.skipIf(os.name == 'nt', 'dartgo has no Windows release')
class DartgoTest(unittest.TestCase):
    def run_script(self, *args, curl='exit 22', system=None, extra_stubs=None,
                   script_text=None, cache_subdir='cache', shell='sh'):
        with tempfile.TemporaryDirectory() as directory:
            stubs = {'curl': curl, 'flutter': 'echo "flutter $*"; exit 3', 'dart': 'echo "dart $*"; exit 4'}
            if system:
                stubs['uname'] = f'echo {system}'
            if extra_stubs:
                stubs.update(extra_stubs)
            for name, body in stubs.items():
                path = Path(directory) / name
                path.write_text(f'#!/bin/sh\n{body}\n')
                path.chmod(0o755)
            script = SCRIPT
            if script_text is not None:
                script = Path(directory) / 'dartgo.sh'
                script.write_text(script_text)
                script.chmod(0o755)
            cache = Path(directory) / cache_subdir
            result = subprocess.run([shell, str(script), *args], capture_output=True, text=True, env={
                **os.environ, 'PATH': directory + os.pathsep + os.environ['PATH'], 'XDG_CACHE_HOME': str(cache)})
            left = sorted(path.name for path in cache.glob('prism/*/*'))
            return result, left

    def test_without_dartgo_the_stock_command_runs(self):
        for kwargs in ({}, {'system': 'MINGW64_NT'}):
            for args, output, code in ((('test', '--no-pub', 'a b'), 'flutter test --no-pub a b\n', 3),
                                       (('format', 'lib'), 'dart format lib\n', 4)):
                with self.subTest(args=args, **kwargs):
                    result, left = self.run_script(*args, **kwargs)
                    self.assertEqual((result.stdout, result.returncode, left), (output, code, []), result.stderr)

    def test_zero_args_fallback_runs_stock_dart_and_keeps_exit_code(self):
        for kwargs in ({}, {'system': 'MINGW64_NT'}):
            with self.subTest(**kwargs):
                result, left = self.run_script(**kwargs)
                self.assertEqual((result.stdout, result.returncode, left), ('dart \n', 4, []), result.stderr)

    def test_a_download_with_another_checksum_does_not_run(self):
        result, left = self.run_script('test', curl='for last; do :; done; while [ "$1" != -o ]; do shift; done; echo x > "$2"')
        self.assertEqual((result.returncode, result.stdout, left), (1, '', []))
        self.assertIn('wrong checksum', result.stderr)

    def test_install_works_with_spaces_in_cache_path_and_sha256sum_only(self):
        name = host_archive_name()
        if not name:
            self.skipTest('host has no dartgo release')
        with tempfile.TemporaryDirectory() as pkg_dir:
            archive, digest = make_archive(pkg_dir, name, exit_code=7)
            patched = re.sub(r'(?<=sum=)\w+', digest, SCRIPT.read_text())
            curl = f'while [ "$1" != -o ]; do shift; done; cp "{archive}" "$2"'
            # Stub sha256sum and break shasum to prove minimal Linux without Perl shasum works.
            sha256sum = 'python3 -c "import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest() + \'  -\')"'
            result, left = self.run_script(
                'test', 'a b',
                curl=curl,
                extra_stubs={'sha256sum': sha256sum, 'shasum': 'echo shasum-broken >&2; exit 99'},
                script_text=patched,
                cache_subdir='cache with spaces',
            )
            self.assertEqual((result.stdout, result.returncode, left), ('dartgo test a b\n', 7, [name]), result.stderr)

    def test_concurrent_first_runs_do_not_nest_directories_or_fail_on_empty_dir(self):
        name = host_archive_name()
        if not name:
            self.skipTest('host has no dartgo release')
        with tempfile.TemporaryDirectory() as work:
            archive, digest = make_archive(work, name, exit_code=7)
            patched = re.sub(r'(?<=sum=)\w+', digest, SCRIPT.read_text())
            script = Path(work) / 'dartgo.sh'
            script.write_text(patched)
            script.chmod(0o755)
            version = re.search(r'^version=(\S+)', patched, re.M).group(1)

            for scenario in ('winner_installs_during_download', 'empty_target_dir_exists'):
                with self.subTest(scenario=scenario):
                    cache = Path(work) / f'cache-{scenario}'
                    target = cache / 'prism' / f'dartgo-{version}' / name
                    if scenario == 'empty_target_dir_exists':
                        target.mkdir(parents=True)
                        curl_body = f'while [ "$1" != -o ]; do shift; done; cp "{archive}" "$2"'
                    else:
                        # Simulate another worktree winning the race while curl runs.
                        curl_body = (
                            f'mkdir -p "{target}"\n'
                            f'printf "#!/bin/sh\\necho winner\\nexit 7\\n" > "{target}/dartgo"\n'
                            f'chmod +x "{target}/dartgo"\n'
                            f'while [ "$1" != -o ]; do shift; done; cp "{archive}" "$2"'
                        )
                    bin_dir = Path(work) / f'bin-{scenario}'
                    bin_dir.mkdir()
                    (bin_dir / 'curl').write_text(f'#!/bin/sh\n{curl_body}\n')
                    (bin_dir / 'curl').chmod(0o755)
                    result = subprocess.run(
                        ['sh', str(script), 'test'],
                        capture_output=True, text=True,
                        env={**os.environ, 'PATH': str(bin_dir) + os.pathsep + os.environ['PATH'],
                             'XDG_CACHE_HOME': str(cache)},
                    )
                    self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                    self.assertFalse((target / name).exists(), f'nested {name}/{name} directory created')
                    self.assertEqual(sorted(p.name for p in (cache / 'prism' / f'dartgo-{version}').iterdir()), [name])

    def test_interrupted_download_cleans_up_temp_dir_and_does_not_run_stock(self):
        shells = ['sh']
        if shutil.which('zsh'):
            shells.append('zsh')
        for shell in shells:
            with self.subTest(shell=shell), tempfile.TemporaryDirectory() as directory:
                bin_dir = Path(directory) / 'bin'
                bin_dir.mkdir()
                (bin_dir / 'curl').write_text('#!/bin/sh\necho READY\nexec sleep 10\n')
                (bin_dir / 'curl').chmod(0o755)
                (bin_dir / 'flutter').write_text('#!/bin/sh\necho STOCK_RAN\nexit 0\n')
                (bin_dir / 'flutter').chmod(0o755)
                cache = Path(directory) / 'cache'
                proc = subprocess.Popen(
                    [shell, str(SCRIPT), 'test'],
                    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                    start_new_session=True,
                    env={**os.environ, 'PATH': str(bin_dir) + os.pathsep + os.environ['PATH'],
                         'XDG_CACHE_HOME': str(cache)},
                )
                self.assertEqual(proc.stdout.readline().strip(), 'READY')
                os.killpg(proc.pid, signal.SIGTERM)
                out, err = proc.communicate(timeout=5)
                left = [p.name for p in cache.glob('prism/*/*')]
                self.assertNotEqual(proc.returncode, 0, out + err)
                self.assertNotIn('STOCK_RAN', out)
                self.assertEqual(left, [], f'leftover temp dirs under {shell}: {left}')

    def test_the_release_supports_the_flutter_version_of_the_project(self):
        flutter = json.loads((ROOT / '.fvmrc').read_text())['flutter']
        self.assertIn(f'for Flutter {flutter} only', SCRIPT.read_text(),
                      'dartgo runs the slow stock commands for a Flutter version it does not know')


if __name__ == '__main__':
    unittest.main()
