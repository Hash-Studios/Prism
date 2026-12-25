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
        self.env = {**os.environ, 'PRISM_HEAVY_LOCK': str(self.dir / 'lock'), 'PRISM_HEAVY_MIN_FREE': '0',
                    'PRISM_HEAVY_STOP_SECONDS': '1'}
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

    def test_nested_invocation_with_same_lock_does_not_deadlock(self):
        process = subprocess.Popen(
            [sys.executable, str(HEAVY), '--', sys.executable, str(HEAVY), '--',
             sys.executable, '-c', self.TOUCH, str(self.dir)],
            env=self.env, stderr=subprocess.PIPE, text=True)
        _, stderr = process.communicate(timeout=10)
        self.assertEqual(process.returncode, 0, stderr)
        self.assertTrue((self.dir / 'second').exists())

    def test_bypass_paths_forward_signals_and_preserve_signal_exit_code(self):
        hold_with_pid = (
            'import os,pathlib,sys,time; d=pathlib.Path(sys.argv[1]); '
            '(d/"child.pid").write_text(str(os.getpid())); (d/"held").touch(); time.sleep(60)'
        )
        for env in ({'CI': 'true'}, {'PRISM_HEAVY': '0'}):
            with self.subTest(env=env):
                (self.dir / 'held').unlink(missing_ok=True)
                (self.dir / 'child.pid').unlink(missing_ok=True)
                process = self.start(hold_with_pid, **env)
                self.wait_for('held')
                child_pid = int((self.dir / 'child.pid').read_text().strip())
                process.send_signal(signal.SIGTERM)
                process.communicate(timeout=10)
                self.assertEqual(process.returncode, -signal.SIGTERM)
                self.assertEqual(child_pid, process.pid)

    def test_sigkill_crash_does_not_leave_a_stale_lock(self):
        hold_with_pid = (
            'import os,pathlib,sys,time; d=pathlib.Path(sys.argv[1]); '
            '(d/"child.pid").write_text(str(os.getpid())); (d/"held").touch(); time.sleep(60)'
        )
        first = self.start(hold_with_pid)
        self.wait_for('held')
        child_pid = int((self.dir / 'child.pid').read_text().strip())
        try:
            first.send_signal(signal.SIGKILL)
            first.wait(timeout=10)
            first.stderr.close()
            second = self.start(self.TOUCH)
            _, stderr = second.communicate(timeout=10)
            self.assertEqual(second.returncode, 0, stderr)
            self.assertTrue((self.dir / 'second').exists())
        finally:
            try:
                os.kill(child_pid, signal.SIGKILL)
            except ProcessLookupError:
                pass

    def test_detached_child_daemon_does_not_inherit_the_lock(self):
        daemon_pid_file = self.dir / 'daemon.pid'
        spawn_daemon = (
            'import pathlib, subprocess, sys; '
            'p = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"], '
            'stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, '
            'start_new_session=True); '
            '(pathlib.Path(sys.argv[1]) / "daemon.pid").write_text(str(p.pid))'
        )
        first = self.start(spawn_daemon)
        _, stderr = first.communicate(timeout=10)
        self.assertEqual(first.returncode, 0, stderr)
        daemon_pid = int(daemon_pid_file.read_text().strip())
        try:
            second = self.start(self.TOUCH)
            _, stderr = second.communicate(timeout=10)
            self.assertEqual(second.returncode, 0, stderr)
            self.assertTrue((self.dir / 'second').exists())
        finally:
            try:
                os.kill(daemon_pid, signal.SIGKILL)
            except ProcessLookupError:
                pass

    def test_sigint_while_waiting_exits_130_without_traceback(self):
        # A shell starts background jobs with SIGINT ignored, and child processes inherit that.
        self.addCleanup(signal.signal, signal.SIGINT, signal.signal(signal.SIGINT, signal.default_int_handler))
        first = self.start(self.HOLD)
        self.wait_for('held')
        second = self.start(self.TOUCH)
        self.assertIn('waiting for pid', second.stderr.readline())
        second.send_signal(signal.SIGINT)
        _, stderr = second.communicate(timeout=10)
        self.assertEqual(second.returncode, 128 + signal.SIGINT)
        self.assertNotIn('Traceback', stderr)
        first.terminate()
        first.communicate(timeout=10)

    def test_a_signal_stops_the_whole_command_before_the_lock_is_free(self):
        # The shell dies at once. Its child ignores SIGTERM, so only the group kill ends it.
        first = subprocess.Popen([sys.executable, str(HEAVY), '--', '/bin/sh', '-c', '"$0" -c "$1" "$2"; true',
                                  sys.executable, self.STUBBORN, str(self.dir)],
                                 env=self.env, stderr=subprocess.PIPE, text=True)
        self.wait_for('held')
        first.send_signal(signal.SIGTERM)
        first.communicate(timeout=30)
        self.assertEqual(first.returncode, 128 + signal.SIGTERM)
        self.assert_gone(int((self.dir / 'child.pid').read_text()))

    STUBBORN = ('import os,pathlib,signal,sys,time; signal.signal(signal.SIGTERM, signal.SIG_IGN); '
                'd=pathlib.Path(sys.argv[1]); (d/"child.pid").write_text(str(os.getpid())); '
                '(d/"held").touch(); time.sleep(60)')

    def assert_gone(self, pid):
        # The process is dead, but its new parent may need a moment to collect it.
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            state = subprocess.run(['ps', '-o', 'stat=', '-p', str(pid)], capture_output=True, text=True).stdout.strip()
            if not state or state.startswith('Z'):
                return
            time.sleep(0.1)
        self.fail(f'process {pid} still runs')

    def test_a_command_that_ignores_sigterm_is_killed(self):
        first = self.start(self.STUBBORN)
        self.wait_for('held')
        first.send_signal(signal.SIGTERM)
        first.communicate(timeout=30)
        self.assertEqual(first.returncode, 128 + signal.SIGKILL)

    def test_a_signal_also_stops_a_nested_command(self):
        first = subprocess.Popen(
            [sys.executable, str(HEAVY), '--', '/bin/sh', '-c', '"$0" "$1" -- "$0" -c "$2" "$3"; true',
             sys.executable, str(HEAVY), self.STUBBORN, str(self.dir)],
            env=self.env, stderr=subprocess.PIPE, text=True)
        self.wait_for('held')
        first.send_signal(signal.SIGTERM)
        first.communicate(timeout=30)
        self.assert_gone(int((self.dir / 'child.pid').read_text()))

    def test_a_marker_from_an_earlier_owner_does_not_skip_the_queue(self):
        first = self.start(self.HOLD)
        self.wait_for('held')
        second = self.start(self.TOUCH, PRISM_HEAVY_HELD='1-1')
        self.assertIn('waiting for pid', second.stderr.readline())
        self.assertFalse((self.dir / 'second').exists())
        for process in (first, second):
            process.terminate()
            process.communicate(timeout=20)

    def test_empty_lock_env_falls_back_to_default_location(self):
        process = self.start(self.TOUCH, PRISM_HEAVY_LOCK='', HOME=str(self.dir))
        _, stderr = process.communicate(timeout=10)
        self.assertEqual(process.returncode, 0, stderr)
        self.assertTrue((self.dir / 'second').exists())
        self.assertTrue((self.dir / '.cache/prism/heavy.lock').is_file())


if __name__ == '__main__':
    unittest.main()
