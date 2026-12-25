#!/usr/bin/env python3
"""Runs one heavy command at a time on this machine, across all Prism worktrees.

    python3 tool/heavy.py -- fvm flutter test --no-pub

Full test runs and native builds from parallel agent sessions took this project's Mac to a load of 392 on 18 cores.
A second command waits for the first one. On macOS it also waits for free memory.

Ctrl-C or SIGTERM stops the whole command before the next one starts. SIGKILL on this process does not: it frees the
lock, but the command keeps running.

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
STOP_SECONDS = float(os.environ.get('PRISM_HEAVY_STOP_SECONDS') or 10)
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


def wait_for_lock(lock, held):
    """Returns False when one of the commands in held, a parent of this one, holds the lock."""
    import fcntl  # Not on Windows, where main() does not call this.
    waited = 0
    while True:
        try:
            # The system drops this lock when the process ends, so a crash cannot leave a stale one.
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return True
        except BlockingIOError:
            lock.seek(0)
            owner, _, description = lock.read().strip().partition(' ')
            if owner in held:
                return False
            if waited % 60 == 0:
                say(f'waiting for {description or "another command"} ({waited} s)')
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


def signal_group(group, number):
    """Returns whether the process group still exists."""
    try:
        os.killpg(group, number)
        return True
    except (ProcessLookupError, PermissionError):  # macOS gives PermissionError when only zombies are left.
        return False


def replace_process(command):
    """Becomes the command, so it keeps its process group, signals and exit code."""
    if os.name == 'nt':
        sys.exit(subprocess.run([shutil.which(command[0]) or command[0], *command[1:]]).returncode)
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)  # Python ignores it, and the command would inherit that.
    os.execvp(command[0], command)


def run(command, env):
    # Python opens files as non-inheritable, so a Gradle daemon that outlives the command does not keep the lock.
    child, received = None, []

    def forward(number, _frame):
        received.append((number, time.monotonic()))
        if child:
            signal_group(child.pid, number)

    for name in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(name, forward)
    # A session of its own, so that a signal reaches everything the command started, and not only a shell in between.
    child = subprocess.Popen(command, env=env, start_new_session=True)
    for number, _ in received:
        signal_group(child.pid, number)
    # After a signal, keep the lock until everything is gone, and kill what is left after STOP_SECONDS.
    killed = False
    while child.poll() is None or (received and signal_group(child.pid, 0)):
        if received:
            waited = time.monotonic() - received[0][1]
            if waited > STOP_SECONDS and not killed:
                killed = signal_group(child.pid, signal.SIGKILL)
            elif waited > 2 * STOP_SECONDS:
                break
        time.sleep(0.1)
    status = child.wait()
    return 128 - status if status < 0 else status


def main():
    command = sys.argv[1:]
    if command[:1] == ['--']:
        command = command[1:]
    if not command:
        sys.exit(__doc__)
    if os.environ.get('CI') == 'true' or os.environ.get('PRISM_HEAVY') == '0' or os.name == 'nt':
        replace_process(command)
    path = lock_path()
    owner = f'{os.getpid()}-{time.time_ns()}'
    held = [entry for entry in os.environ.get(HELD_ENV, '').split(os.pathsep) if entry]
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        with open(path, 'a+') as lock:
            if not wait_for_lock(lock, held):
                replace_process(command)
            lock.truncate(0)
            lock.write(f'{owner} pid {os.getpid()} in {os.getcwd()}: {" ".join(command)[:200]}\n')
            lock.flush()
            if not wait_for_memory():
                sys.exit(75)
            child_env = {**os.environ, HELD_ENV: os.pathsep.join([*held, owner])}
            sys.exit(run(command, child_env))
    except KeyboardInterrupt:
        sys.exit(128 + signal.SIGINT)


if __name__ == '__main__':
    main()
