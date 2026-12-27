# SPDX-License-Identifier: Apache-2.0
"""Verify user attribute changes directly, including failures and links."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, success=True):
    p = subprocess.run([sys.argv[1], "setfattr", *args], capture_output=True, timeout=5)
    assert not p.stdout and p.returncode == (0 if success else 1), p
    assert bool(p.stderr) != success, p


with tempfile.TemporaryDirectory() as tmp:
    file = Path(tmp) / "file"
    file.write_bytes(b"original")
    link = Path(tmp) / "link"
    link.symlink_to(file)
    key = "user.note"
    run("-n", key, file)
    assert os.getxattr(file, key) == b""
    run("-n", key, "-v", "café", Path(tmp) / "missing", link, success=False)
    assert os.getxattr(file, key) == "café".encode()
    run("-h", "-x", key, link, success=False)
    run("-x", key, "-v", "unexpected", file, success=False)
    assert os.getxattr(file, key) == "café".encode()
    run("-x", key, file)
    assert key not in os.listxattr(file)
    assert file.read_bytes() == b"original"
