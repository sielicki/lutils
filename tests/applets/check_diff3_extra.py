# SPDX-License-Identifier: Apache-2.0
"""Check diff3 merge labels and the fallback to operand names."""

from pathlib import Path
import subprocess
import sys
import tempfile


def merge(*options, status):
    result = subprocess.run(
        [sys.argv[1], "diff3", *options, "left", "base", "right"],
        cwd=work, capture_output=True, timeout=10,
    )
    assert result.returncode == status, result
    assert bool(result.stderr) == (status == 2), result
    return result.stdout


with tempfile.TemporaryDirectory() as work:
    Path(work, "left").write_bytes(b"L\n")
    Path(work, "base").write_bytes(b"B\n")
    Path(work, "right").write_bytes(b"R\n")

    assert merge("--merge", "-L", "my copy", "--label=old", "-Lnew", status=1) == (
        b"<<<<<<< my copy\nL\n||||||| old\nB\n=======\nR\n>>>>>>> new\n"
    )
    assert merge("-m", "--label", "--help", status=1) == (
        b"<<<<<<< --help\nL\n||||||| base\nB\n=======\nR\n>>>>>>> right\n"
    )
    assert merge("-m", "-La", "-Lb", "-Lc", "-Ld", status=2) == b""

    Path(work, "right").write_bytes(b"B\n")
    assert merge("--merge", "-Lmine", status=0) == b"L\n"
