import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest

HEAVY = Path(__file__).with_name('heavy.py')


@unittest.skipIf(os.name == 'nt', 'heavy.py does not lock on Windows')
class HeavyTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)
        self.env = {**os.environ, 'PRISM_HEAVY_LOCK': str(self.dir / 'lock'), 'PRISM_HEAVY_MIN_FREE': '0'}
        for name in ('CI', 'PRISM_HEAVY'):
            self.env.pop(name, None)

    def start(self, code, **env):
        return subprocess.Popen([sys.executable, str(HEAVY), '--', sys.executable, '-c', code, str(self.dir)],
                                env={**self.env, **env}, stderr=subprocess.PIPE, text=True)

    def wait_for(self, name):
        deadline = time.monotonic() + 20
        while not (self.dir / name).exists():
            self.assertLess(time.monotonic(), deadline, f'{name} did not appear')
            time.sleep(0.05)

    HOLD = 'import pathlib,sys,time; d=pathlib.Path(sys.argv[1]); (d/"held").touch(); time.sleep(60)'
    TOUCH = 'import pathlib,sys; (pathlib.Path(sys.argv[1])/"second").touch()'

    def test_passes_the_exit_code_through(self):
        process = self.start('raise SystemExit(7)')
        process.communicate(timeout=20)
        self.assertEqual(process.returncode, 7)

    def test_a_second_command_waits_until_the_first_one_ends(self):
        first = self.start(self.HOLD)
        self.wait_for('held')
        second = self.start(self.TOUCH)
        self.assertIn('waiting for pid', second.stderr.readline())
        self.assertFalse((self.dir / 'second').exists())
        first.send_signal(signal.SIGTERM)
        first.communicate(timeout=20)
        self.assertEqual(first.returncode, 128 + signal.SIGTERM)
        second.communicate(timeout=20)
        self.assertEqual(second.returncode, 0)
        self.assertTrue((self.dir / 'second').exists())

    def test_ci_and_the_off_switch_do_not_wait(self):
        first = self.start(self.HOLD)
        self.wait_for('held')
        for env in ({'CI': 'true'}, {'PRISM_HEAVY': '0'}):
            with self.subTest(env=env):
                process = self.start('pass', **env)
                process.communicate(timeout=20)
                self.assertEqual(process.returncode, 0)
        first.terminate()
        first.communicate(timeout=20)


if __name__ == '__main__':
    unittest.main()
