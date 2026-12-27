# SPDX-License-Identifier: Apache-2.0
"""Explicit symlinks must never cause the target's flags to be printed."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    file = Path(tmp) / "file"
    file.write_bytes(b"content")
    link = Path(tmp) / "link"
    link.symlink_to(file)
    p = subprocess.run([sys.argv[1], "lsattr", link], capture_output=True, timeout=5)
    assert p.returncode == 0 and not p.stdout and p.stderr, p
    assert file.read_bytes() == b"content"
