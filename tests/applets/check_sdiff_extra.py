# SPDX-License-Identifier: Apache-2.0
"""Check sdiff left-column rendering and common-line suppression."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(flags, left, right, expected, status):
    with tempfile.TemporaryDirectory() as work:
        Path(work, "left").write_bytes(left)
        Path(work, "right").write_bytes(right)
        proc = subprocess.run(
            [sys.argv[1], "sdiff", *flags, "--width=13", "left", "right"],
            cwd=work, capture_output=True, timeout=10,
        )
        if (proc.returncode, proc.stdout, proc.stderr) != (status, expected, b""):
            raise AssertionError(f"{flags}: {proc!r}")


check(["-l"], b"same\none\n", b"same\ntwo\n", b"same  (\none   | two\n", 1)
check(["--left-column"], b"longer\n\nend", b"longer\n\nend", b"longe (\n      (\nend   (", 0)
check(["-s", "-l"], b"same\none\n", b"same\n", b"one   <\n", 1)
