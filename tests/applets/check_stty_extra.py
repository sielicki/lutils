# SPDX-License-Identifier: Apache-2.0
"""Check canonical input mode on a private pseudoterminal."""
import os
import pty
import subprocess
import sys
import termios


def stty(fd, option):
    result = subprocess.run(
        [sys.argv[1], "stty", option], stdin=fd, capture_output=True, timeout=5,
    )
    assert result.returncode == 0 and not result.stderr, (option, result)
    return result.stdout


master, slave = pty.openpty()
try:
    original = termios.tcgetattr(slave)[3]
    for option, expected in (
        ("-icanon", original & ~termios.ICANON),
        ("icanon", original | termios.ICANON),
    ):
        assert stty(slave, option) == b""
        assert termios.tcgetattr(slave)[3] == expected
        assert option.encode() in stty(slave, "-a").split()
finally:
    os.close(slave)
    os.close(master)
