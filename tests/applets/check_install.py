# SPDX-License-Identifier: Apache-2.0
"""Check publication failures and directory permissions under a restrictive umask."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    src = root / "src"
    dst = root / "dst"
    src.write_bytes(b"new")
    dst.write_bytes(b"old")
    backup = root / "dst~"
    backup.write_bytes(b"prior")
    link = root / "link"
    link.symlink_to("dst~")
    original = dst.stat()

    for args in (("-b", "missing", "dst"),
                 ("-bs", "--strip-program=./absent", "src", "dst"),
                 ("-b", "dst", "dst"),
                 ("-b", "link", "dst"),
                 ("-b", "./link", "link")):
        result = subprocess.run([sys.argv[1], "install", *args], cwd=root,
                                capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr, (args, result)
        assert os.path.samestat(original, dst.stat()) and dst.read_bytes() == b"old"
        assert link.is_symlink() and link.read_bytes() == b"prior"
        assert set(root.iterdir()) == {src, dst, link, backup}

    subprocess.run([sys.argv[1], "install", "-Dm640", "src", "lib/nested/file"],
                   cwd=root, umask=0o077, check=True, timeout=5)
    for directory in (root / "lib", root / "lib/nested"):
        assert directory.stat().st_mode & 0o777 == 0o755
    assert (root / "lib/nested/file").stat().st_mode & 0o777 == 0o640
