# SPDX-License-Identifier: Apache-2.0
"""Check verbose mesg output and permissions on a private terminal."""
import os
import pty
import stat
import subprocess
import sys


def check(*args, status, output, mode):
    result = subprocess.run(
        [sys.argv[1], "mesg", *args], stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=slave, timeout=5,
    )
    assert (result.returncode, result.stdout) == (status, output), (args, result)
    actual = stat.S_IMODE(os.fstat(slave).st_mode)
    assert actual == mode, (args, oct(actual), oct(mode))


master, slave = pty.openpty()
try:
    os.fchmod(slave, 0o600)
    check("-v", "y", status=0, output=b"write access to your terminal is allowed\n", mode=0o620)
    check("--verbose", status=0, output=b"is y\n", mode=0o620)
    check("--verbose", "--", "n", status=1,
          output=b"write access to your terminal is denied\n", mode=0o600)
    check("-v", status=1, output=b"is n\n", mode=0o600)
    check("y", status=0, output=b"", mode=0o620)
    check("--", "-v", "n", status=2, output=b"", mode=0o620)
finally:
    os.close(slave)
    os.close(master)
