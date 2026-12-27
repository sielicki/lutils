# SPDX-License-Identifier: Apache-2.0
"""Check truncation, non-regular files and bounded reads of sparse images."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


cmd = [sys.argv[1], "blkid"]
with tempfile.TemporaryDirectory() as root:
    path = Path(root, "disk")
    path.write_bytes(b"XFSB")
    p = subprocess.run([*cmd, path], capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (0, b"", b""), p
    with path.open("r+b") as image:
        image.truncate(1 << 30)
    p = subprocess.run([*cmd, path], capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (0, f'{path}: TYPE="xfs"\n'.encode(), b""), p
    link = Path(root, "link")
    link.symlink_to(path)
    fifo = Path(root, "pipe")
    os.mkfifo(fifo)
    for args in [[], [link], [fifo], [root]]:
        p = subprocess.run([*cmd, *args], capture_output=True, timeout=5)
        assert p.returncode == 1 and p.stderr and not p.stdout, p
