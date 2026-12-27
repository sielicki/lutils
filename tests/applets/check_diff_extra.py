# SPDX-License-Identifier: Apache-2.0
"""Compare case-insensitive diff output and status with GNU diff."""

from pathlib import Path
import subprocess
import sys
import tempfile

BINARY = Path(sys.argv[1]).resolve()


def check(left, right, *options):
    with tempfile.TemporaryDirectory() as work:
        Path(work, "a").write_bytes(left)
        Path(work, "b").write_bytes(right)

        def run(*command):
            result = subprocess.run(
                [*command, *options, "a", "b"], cwd=work, capture_output=True, timeout=10
            )
            return result.returncode, result.stdout, result.stderr

        expected = run("diff")
        actual = run(BINARY, "diff")
        if actual != expected:
            raise AssertionError(f"{options}: expected {expected!r}, got {actual!r}")


check(b"Alpha\n", b"ALPHA\n")
check(b"Alpha\n", b"ALPHA\n", "-i")
check(b"Alpha\n", b"ALPHA\n", "--ignore-case", "-q")
check(b"Two Words\n", b"TWO  WORDS\n", "-i", "-b")

before = b"Header\nOld Value\nFooter\n"
after = b"HEADER\nNEW Value\nFOOTER\n"
check(before, after, "--ignore-case")
check(before, after, "-i", "-u", "--label", "a", "--label", "b")
check(b"Two Words\nOld\n", b"TWO  WORDS\nNEW\n", "-i", "-b")
