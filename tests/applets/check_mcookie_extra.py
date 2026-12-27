# SPDX-License-Identifier: Apache-2.0
"""Check that mcookie keeps its randomness diagnostic separate from the cookie."""

import re
import subprocess
import sys


def run(*args):
    return subprocess.run(
        [sys.argv[1], "mcookie", *args], capture_output=True, timeout=10
    )


for flags in ((), ("-v",), ("--verbose",), ("-v", "--verbose", "--")):
    result = run(*flags)
    assert result.returncode == 0, flags
    assert re.fullmatch(rb"[0-9a-f]{32}\n", result.stdout), flags
    assert result.stderr == (b"Got 16 bytes from /dev/urandom\n" if flags else b""), flags

for flags in (("-v", "--unknown"), ("--", "-v")):
    result = run(*flags)
    assert result.returncode == 1 and result.stderr and not result.stdout, flags
