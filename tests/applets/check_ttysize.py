# SPDX-License-Identifier: Apache-2.0
"""Verify actual row and column order on a controlled terminal."""
import os
import pty
import subprocess
import sys
import termios


master, slave = pty.openpty()
try:
    termios.tcsetwinsize(slave, (43, 117))
    for args, expected in [([], b"117 43\n"), (["h", "w"], b"43 117\n")]:
        p = subprocess.run([sys.argv[1], "ttysize", *args], stdin=slave,
                           capture_output=True, timeout=5)
        assert (p.returncode, p.stdout, p.stderr) == (0, expected, b""), p
finally:
    os.close(slave)
    os.close(master)
