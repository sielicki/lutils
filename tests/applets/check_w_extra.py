# SPDX-License-Identifier: Apache-2.0
"""Check w's header options with a foreground process even on headless CI."""
import fcntl
import os
import subprocess
import sys
import termios


def claim_terminal():
    os.setsid()
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)


def run(*args):
    master, slave = os.openpty()
    try:
        with subprocess.Popen(
            [sys.argv[1], "w", *args], stdin=slave, preexec_fn=claim_terminal,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        ) as child:
            output, errors = child.communicate(timeout=15)
            assert child.returncode == 0 and not errors, (args, errors)
            lines = output.splitlines()
            # As the session leader and foreground process, w should list itself.
            pid = str(child.pid)
            assert any(line.split()[2:4] == [pid, pid] for line in lines), lines
            return lines
    finally:
        os.close(slave)
        os.close(master)


header = "UID TTY_NR SESSION PID WHAT"
default = run()
assert "load average:" in default[0] and default[1] == header, default
for option in ("-h", "--no-header"):
    rows = run(option)
    assert header not in rows and all("load average:" not in row for row in rows), rows
