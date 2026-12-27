# SPDX-License-Identifier: Apache-2.0
"""Exercise raw and canonical targets without depending on external link tools."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args, output, status=0):
    result = subprocess.run([sys.argv[1], "readlink", *args], cwd=root,
                            capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (status, output, b""), result


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "file").write_bytes(b"data")
    (root / "dir").mkdir()
    (root / "dir/link").symlink_to("../file")
    (root / "-dangling").symlink_to("missing/leaf")
    target = b"dir/" * 80 + b"\xff"
    os.symlink(target, root / "long")

    check("dir/link", output=b"../file\n")
    check("--", "-dangling", output=b"missing/leaf\n")
    check("long", output=target + b"\n")
    check("-n", "long", output=target)
    check("--no-newline", "--zero", "long", output=target)
    check("file", output=b"", status=1)
    check("-z", "--", "dir/link", "file", "-dangling",
          output=b"../file\0missing/leaf\0", status=1)
    check("-f", "dir/link", output=os.fsencode((root / "file").resolve()) + b"\n")
    check("-e", "-z", "dir/link", output=os.fsencode((root / "file").resolve()) + b"\0")
    check("-m", "future/file", output=os.fsencode(root.resolve() / "future/file") + b"\n")
