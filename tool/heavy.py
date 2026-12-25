#!/usr/bin/env python3
"""Runs one heavy command at a time on this machine, across all Prism worktrees.

    python3 tool/heavy.py -- fvm flutter test --no-pub

Full test runs and native builds from parallel agent sessions took this project's Mac to a load of 392 on 18 cores.
A second command waits for the first one. On macOS it also waits for free memory.

CI runs the command at once. PRISM_HEAVY=0 does the same on a developer machine.
PRISM_HEAVY_MIN_FREE sets the free memory to wait for, in percent (default 35, 0 turns the check off).
"""

import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import time

MEMORY_WAIT_SECONDS = 600
HELD_ENV = 'PRISM_HEAVY_HELD'


def lock_path():
    return Path(os.environ.get('PRISM_HEAVY_LOCK') or Path.home() / '.cache/prism/heavy.lock')


def say(text):
    print(f'heavy: {text}', file=sys.stderr, flush=True)


def free_memory_percent():
    """Returns None where macOS memory_pressure is not available."""
    try:
        output = subprocess.run(['memory_pressure', '-Q'], capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    match = re.search(r'free percentage: (\d+)%', output)
    return int(match[1]) if match else None


def wait_for_lock(lock):
    import fcntl  # Not on Windows, where main() does not call this.
    waited = 0
    while True:
        try:
            # The system drops this lock when the process ends, so a crash cannot leave a stale one.
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return
        except BlockingIOError:
            if waited % 60 == 0:
                lock.seek(0)
                say(f'waiting for {lock.read().strip() or "another command"} ({waited} s)')
            time.sleep(2)
            waited += 2


def wait_for_memory():
    minimum = int(os.environ.get('PRISM_HEAVY_MIN_FREE') or '35')
    if minimum <= 0:
        return True
    for waited in range(0, MEMORY_WAIT_SECONDS + 1, 10):
        free = free_memory_percent()
        if free is None or free >= minimum:
            return True
        if waited % 60 == 0:
            say(f'waiting for memory: {free}% free, need {minimum}% ({waited} s)')
        if waited < MEMORY_WAIT_SECONDS:
            time.sleep(10)
    say(f'memory stayed under {minimum}% free, so nothing ran. Set PRISM_HEAVY_MIN_FREE=0 to run anyway.')
    return False


def run(command, env=None):
    if os.name == 'nt':
        resolved = shutil.which(command[0])
        if resolved:
            command = [resolved, *command[1:]]
        return subprocess.run(command, env=env).returncode
    # Python opens files as non-inheritable, so a Gradle daemon that outlives the command does not keep the lock.
    child = subprocess.Popen(command, env=env)
    def forward(number, _frame):
        try:
            child.send_signal(number)
        except ProcessLookupError:
            pass
    for name in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(name, forward)
    status = child.wait()
    return 128 - status if status < 0 else status


def main():
    command = sys.argv[1:]
    if command[:1] == ['--']:
        command = command[1:]
    if not command:
        sys.exit(__doc__)
    if os.environ.get('CI') == 'true' or os.environ.get('PRISM_HEAVY') == '0' or os.name == 'nt':
        sys.exit(run(command))
    path = lock_path()
    lock_id = str(path.resolve())
    held = [entry for entry in os.environ.get(HELD_ENV, '').split(os.pathsep) if entry]
    if lock_id in held:
        sys.exit(run(command))
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        with open(path, 'a+') as lock:
            wait_for_lock(lock)
            lock.truncate(0)
            lock.write(f'pid {os.getpid()} in {os.getcwd()}: {" ".join(command)[:200]}\n')
            lock.flush()
            if not wait_for_memory():
                sys.exit(75)
            child_env = {**os.environ, HELD_ENV: os.pathsep.join([*held, lock_id])}
            sys.exit(run(command, env=child_env))
    except KeyboardInterrupt:
        sys.exit(128 + signal.SIGINT)


if __name__ == '__main__':
    main()
