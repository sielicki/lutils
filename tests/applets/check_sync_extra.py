# SPDX-License-Identifier: Apache-2.0
"""Exercise data-only sync on files in a private directory."""
from pathlib import Path
import subprocess
import sys
import tempfile


def sync(cwd, *args, status=0):
    result = subprocess.run(
        [sys.argv[1], "sync", *args], cwd=cwd, capture_output=True, timeout=5
    )
    assert result.returncode == status, (args, result)
    assert result.stdout == b"", result
    if status == 0:
        assert result.stderr == b"", result
    return result.stderr


with tempfile.TemporaryDirectory() as tmp:
    data = Path(tmp, "data")
    data.write_bytes(b"keep this content\n")
    Path(tmp, "-d").touch()
    sync(tmp, "-d", "data")
    sync(tmp, "data", "--data", "--", "-d")
    assert data.read_bytes() == b"keep this content\n"
    assert b"missing" in sync(tmp, "--data", "data", "missing", status=1)
    assert not Path(tmp, "missing").exists()
