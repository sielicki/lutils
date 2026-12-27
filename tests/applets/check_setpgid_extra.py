# SPDX-License-Identifier: Apache-2.0
"""Exercise setpgid foreground handoff in a private session."""
import fcntl
import os
import signal
import subprocess
import sys
import termios


def check(options, expected):
    probe = """
import os, signal, sys
assert os.getpgrp() == os.getpid()
assert signal.SIGTTOU not in signal.pthread_sigmask(signal.SIG_BLOCK, [])
assert sys.argv[1:] == ['-f', '--help']
try:
    tty = os.open('/dev/tty', os.O_RDONLY)
except OSError:
    print('detached')
else:
    print('foreground' if os.tcgetpgrp(tty) == os.getpgrp() else 'background')
"""
    result = subprocess.run(
        [sys.argv[1], "setpgid", *options, sys.executable, "-c", probe, "-f", "--help"],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5,
    )
    assert (result.returncode, result.stdout, result.stderr) == (0, expected + "\n", ""), result


# Keep the CI runner's terminal untouched, even when launched interactively.
os.setsid()
signal.pthread_sigmask(signal.SIG_UNBLOCK, [signal.SIGTTOU])
check(["--foreground"], "detached")
master, slave = os.openpty()
try:
    fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
    check([], "background")
    check(["-f"], "foreground")
    check(["--foreground", "--"], "foreground")
finally:
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
    os.close(slave)
    os.close(master)
