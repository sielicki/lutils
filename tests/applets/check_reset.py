# SPDX-License-Identifier: Apache-2.0
"""Exercise display reset and line settings only on a private pseudo-terminal."""
import os
import pty
import select
import subprocess
import sys
import termios
import tty


master, slave = pty.openpty()
try:
    tty.setraw(slave)
    raw = termios.tcgetattr(slave)
    cmd = [sys.argv[1], "reset"]
    p = subprocess.run(cmd, stdin=slave, capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (0, b"", b""), p
    assert termios.tcgetattr(slave) == raw

    p = subprocess.run(cmd, stdin=slave, stdout=slave, stderr=subprocess.PIPE, timeout=5)
    assert (p.returncode, p.stderr) == (0, b""), p
    assert select.select([master], [], [], 2)[0]
    assert os.read(master, 1024) == b"\x1bc\x1b(B\x1b[m\x1b[J\x1b[?25h"
    restored = termios.tcgetattr(slave)
    assert restored[0] & termios.ICRNL
    assert restored[1] & termios.OPOST
    for flag in (termios.ECHO, termios.ICANON, termios.ISIG):
        assert restored[3] & flag
    assert restored[4:6] == raw[4:6]
finally:
    os.close(slave)
    os.close(master)
