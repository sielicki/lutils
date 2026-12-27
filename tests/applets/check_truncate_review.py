# SPDX-License-Identifier: Apache-2.0
"""Check sparse resizing and file restrictions in a disposable directory."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(command, *args, status=0):
    result = subprocess.run(
        [*command, *args], cwd=root, capture_output=True, timeout=10,
    )
    assert result.returncode == status, result
    assert not result.stdout and bool(result.stderr) == bool(status), result


candidate = [sys.argv[1], "truncate"]
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    size = 8 * 1024 * 1024
    for command, name in [(["truncate"], "reference"), (candidate, "actual")]:
        path = root / name
        path.write_bytes(b"prefix")
        path.chmod(0o200)
        run(command, "-c", "-s", str(size), name, "missing")
        assert not (root / "missing").exists()
        path.chmod(0o600)
        assert path.stat().st_size == size
        with path.open("rb") as stream:
            assert stream.read(7) == b"prefix\0"
            stream.seek(size - 1)
            assert stream.read() == b"\0"
        run(command, "-s", str(size), name + "-new")
        assert (root / (name + "-new")).stat().st_size == size

    # Require holes on filesystems where the system tool can make them.
    for suffix in ("", "-new"):
        if (root / ("reference" + suffix)).stat().st_blocks * 512 < size:
            assert (root / ("actual" + suffix)).stat().st_blocks * 512 < size

    os.mkfifo(root / "pipe")
    (root / "dangling").symlink_to("missing")
    run(candidate, "-s", "2", "pipe", status=1)
    run(candidate, "-s", "2", "dangling", "actual", status=1)
    assert not (root / "missing").exists()
    assert (root / "actual").read_bytes() == b"pr"
    # A FIFO's size field does not describe its contents. Reject it before opening outputs.
    run(candidate, "-r", "pipe", "actual", "missing", status=1)
    assert (root / "actual").read_bytes() == b"pr"
    assert not (root / "missing").exists()
    run(candidate, "-c", "-s", str(2**64 + 1), "missing", status=1)
