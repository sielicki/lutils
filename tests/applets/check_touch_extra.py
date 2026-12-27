# SPDX-License-Identifier: Apache-2.0
"""Check that touch updates only the requested timestamps."""

from datetime import datetime, timezone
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

    # Explicit pre-epoch times still leave the unselected field untouched.
    os.utime(path, ns=old)
    touch("-a", "-d", "@-1.25", path)
    info = path.stat()
    assert (info.st_atime_ns, info.st_mtime_ns) == (-1250000000, old[1])

    touch("-m", missing)
    assert missing.read_bytes() == b""

    # Transfer and shift both reference timestamps without discarding fractions.
    os.utime(path, ns=old)
    touch("-r", path, "-d", "-1 hour", missing)
    info = missing.stat()
    assert (info.st_atime_ns, info.st_mtime_ns) == tuple(n - 3600 * 10**9 for n in old)

    # February 29 rolls into March when the following year is not a leap year.
    touch("-d", "2000-02-29T12:00:00.000000001Z", path)
    touch("-r", path, "-d", "+1 year", missing)
    march = datetime(2001, 3, 1, 12, tzinfo=timezone.utc)
    assert missing.stat().st_mtime_ns == int(march.timestamp()) * 10**9 + 1

    for invalid in ("@9223372036854775808", "@-9223372036854775808.1",
                    "@1.0000000001", "1900-02-29", "2000-02-29T00:00:00+24:00"):
        before = path.stat().st_mtime_ns
        result = subprocess.run([sys.argv[1], "touch", "-d", invalid, path],
                                capture_output=True, timeout=10)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert path.stat().st_mtime_ns == before
