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
import signal
import subprocess
import sys
import time

LOCK = Path(os.environ.get('PRISM_HEAVY_LOCK', Path.home() / '.cache/prism/heavy.lock'))
MEMORY_WAIT_SECONDS = 600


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
    minimum = int(os.environ.get('PRISM_HEAVY_MIN_FREE', '35'))
    for waited in range(0, MEMORY_WAIT_SECONDS + 1, 10):
        free = free_memory_percent()
        if free is None or free >= minimum:
            return True
        if waited % 60 == 0:
            say(f'waiting for memory: {free}% free, need {minimum}% ({waited} s)')
        time.sleep(10)
    say(f'memory stayed under {minimum}% free, so nothing ran. Set PRISM_HEAVY_MIN_FREE=0 to run anyway.')
    return False


def run(command):
    # Python opens files as non-inheritable, so a Gradle daemon that outlives the command does not keep the lock.
    child = subprocess.Popen(command)
    for name in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(name, lambda number, _: child.send_signal(number))
    status = child.wait()
    return 128 - status if status < 0 else status


def main():
    command = sys.argv[1:]
    if command[:1] == ['--']:
        command = command[1:]
    if not command:
        sys.exit(__doc__)
    if os.environ.get('CI') == 'true' or os.environ.get('PRISM_HEAVY') == '0' or os.name == 'nt':
        sys.exit(subprocess.run(command).returncode)
    LOCK.parent.mkdir(parents=True, exist_ok=True)
    with open(LOCK, 'a+') as lock:
        wait_for_lock(lock)
        lock.truncate(0)
        lock.write(f'pid {os.getpid()} in {os.getcwd()}: {" ".join(command)[:200]}\n')
        lock.flush()
        sys.exit(run(command) if wait_for_memory() else 75)


if __name__ == '__main__':
    main()
