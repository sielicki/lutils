# SPDX-License-Identifier: Apache-2.0
"""Check locate output delimiters for paths containing newlines."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args, output, status=0):
    result = subprocess.run(
        [sys.argv[1], "locate", *args], capture_output=True, timeout=10,
    )
    assert result.returncode == status, result
    assert result.stdout == output, result
    assert result.stderr == b"", result


with tempfile.TemporaryDirectory() as work:
    db = Path(work) / "paths.db"
    db.write_bytes(b"/a/hit\nfile\0/b/other\0/c/hit\0")
    matches = b"/a/hit\nfile\0/c/hit\0"
    check("-0", "-d", db, "hit", output=matches)
    check("-d", db, "--null", "hit", output=matches)
    check("-d", db, "hit", output=b"/a/hit\nfile\n/c/hit\n")
    check("-0", "-d", db, "missing", output=b"", status=1)
