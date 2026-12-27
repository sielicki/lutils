# SPDX-License-Identifier: Apache-2.0
"""Match a known process by open descriptor across path aliases."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args, code, output=b""):
    p = subprocess.run([sys.argv[1], "fuser", *args], capture_output=True, timeout=10)
    assert (p.returncode, p.stdout, p.stderr) == (code, output, b""), p


with tempfile.TemporaryDirectory() as work:
    path = Path(work, "data")
    path.write_bytes(b"x")
    hard, link = Path(work, "hard"), Path(work, "link")
    os.link(path, hard)
    link.symlink_to(path)
    other = Path(work, "unused")
    other.write_bytes(b"x")
    expected = f"{os.getpid()} \n".encode()
    with path.open("rb"), path.open("rb"):
        check(hard, code=0, output=expected)
        check(other, path, link, code=0, output=expected)
        check("-s", link, code=0)
        check(other, code=1)
    check("-s", path, code=1)
    for args in ([work], ["-m", path]):
        p = subprocess.run([sys.argv[1], "fuser", *args], capture_output=True, timeout=5)
        assert p.returncode and not p.stdout and p.stderr, p
