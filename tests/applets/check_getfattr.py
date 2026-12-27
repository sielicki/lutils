# SPDX-License-Identifier: Apache-2.0
"""Compare the applet with kernel xattrs, including binary data and links."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def read(*args):
    p = subprocess.run([sys.argv[1], "getfattr", *args], capture_output=True, timeout=5)
    assert p.returncode == 0 and not p.stderr, p
    return p.stdout


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "file"
    path.touch()
    link = Path(tmp) / "link"
    link.symlink_to(path)
    os.setxattr(path, "user.empty", b"")
    os.setxattr(path, "user.content", b"raw\xff\0ignored")
    lines = [os.fsencode(name) + b'="' + os.getxattr(path, name).split(b"\0")[0] + b'"\n'
             for name in os.listxattr(path)]
    expected = b"# file: " + os.fsencode(path) + b"\n" + b"".join(lines) + b"\n"
    assert read(path) == read("-d", path) == expected
    assert read("-n", "user.content", link) == (
        b"# file: " + os.fsencode(link) + b'\nuser.content="raw\xff"\n\n')
    p = subprocess.run([sys.argv[1], "getfattr", "-h", "-n", "user.content", link],
                       capture_output=True, timeout=5)
    assert p.returncode == 1 and p.stderr and b"raw" not in p.stdout, p
