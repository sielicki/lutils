# SPDX-License-Identifier: Apache-2.0
"""Check that touch updates only the requested timestamps."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def touch(*args):
    result = subprocess.run([sys.argv[1], "touch", *args], capture_output=True, timeout=10)
    assert result.returncode == 0 and not result.stdout and not result.stderr, result


with tempfile.TemporaryDirectory() as work:
    path = Path(work, "input")
    path.write_bytes(b"keep")
    old = (946684800123456789, 946684801987654321)
    os.utime(path, ns=old)
    touch("-a", path)
    info = path.stat()
    assert info.st_atime_ns > old[0] and info.st_mtime_ns == old[1]

    missing = Path(work, "missing")
    os.utime(path, ns=old)
    touch("-cm", path, missing)
    info = path.stat()
    assert info.st_atime_ns == old[0] and info.st_mtime_ns > old[1]
    assert not missing.exists()

    os.utime(path, ns=old)
    touch("-a", "-m", path)
    info = path.stat()
    assert info.st_atime_ns > old[0] and info.st_mtime_ns > old[1]
    assert path.read_bytes() == b"keep"

    touch("-m", missing)
    assert missing.read_bytes() == b""
