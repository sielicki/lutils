# SPDX-License-Identifier: Apache-2.0
"""Check private creation of the lutils index, including its initial mode."""

import ctypes
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile


def run(mask, status=0):
    result = subprocess.run(
        [sys.argv[1], "updatedb", "-U", "tree", "-o", "index"],
        cwd=work, umask=mask, capture_output=True, timeout=10,
    )
    assert result.returncode == status and not result.stdout, result
    assert bool(result.stderr) == bool(status), result


with tempfile.TemporaryDirectory() as work:
    root = Path(work) / "tree"
    root.mkdir()
    db = Path(work) / "index"

    # Under umask 0 the initial mode must already be 0600. Watch for a
    # subsequent chmod, which a check of the final mode alone would miss.
    libc = ctypes.CDLL(None, use_errno=True)
    events = libc.inotify_init1(os.O_CLOEXEC)
    assert events >= 0, ctypes.get_errno()
    try:
        IN_ATTRIB = 0x00000004
        assert libc.inotify_add_watch(events, os.fsencode(work), IN_ATTRIB) >= 0, ctypes.get_errno()
        run(0)
        assert not select.select([events], [], [], 0)[0], "metadata changed after creation"
    finally:
        os.close(events)

    expected = os.fsencode(root.resolve()) + b"\0"
    assert db.stat().st_mode & 0o777 == 0o600
    assert db.read_bytes() == expected
    db.unlink()

    run(0o777)
    assert db.stat().st_mode & 0o777 == 0o600
    assert db.read_bytes() == expected
    db.unlink()

    target = Path(work) / "target"
    db.symlink_to(target)
    run(0, status=1)
    assert db.is_symlink() and not target.exists()
    target.write_bytes(b"keep")
    target.chmod(0o640)
    run(0, status=1)
    assert db.is_symlink() and target.read_bytes() == b"keep"
    assert target.stat().st_mode & 0o777 == 0o640
