# SPDX-License-Identifier: Apache-2.0
"""Compare side-by-side column positions and whitespace with GNU sdiff."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(flags, left, right):
    with tempfile.TemporaryDirectory() as work:
        Path(work, "left").write_bytes(left)
        Path(work, "right").write_bytes(right)
        args = ["sdiff", *flags, "left", "right"]
        expected = subprocess.run(args, cwd=work, capture_output=True, timeout=10)
        actual = subprocess.run([sys.argv[1], *args], cwd=work, capture_output=True, timeout=10)
        if (actual.returncode, actual.stdout, actual.stderr) != (
            expected.returncode, expected.stdout, expected.stderr
        ):
            raise AssertionError(f"{args}: expected {expected!r}, got {actual!r}")


check([], b"a\n", b"b\n")
check(["--width=30"], b"one\ntwo\nthree\n", b"one\nTWO\nthree\n")
check(["-w", "40"], b"a\tb\n0123456789abcdefghi\n", b"a\tb\nright  \nextra")
check(["-l", "-w30"], b"same\n\nlast\n", b"same\n\nlast")
check(["-s", "-w30"], b"same\nleft\nextra\n", b"same\nright\n")
check(["-w30"], b"same\n\nend", b"same\n\nend")
