# SPDX-License-Identifier: Apache-2.0
"""Check special file suffixes and recursive link handling on a single tree."""

import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp, socket.socket(socket.AF_UNIX) as sock:
    root = Path(tmp)
    sock.bind(str(root / "socket"))
    os.mkfifo(root / "pipe")
    (root / "tool").touch()
    (root / "tool").chmod(0o710)
    (root / "alias").symlink_to("tool")
    (root / "sub").mkdir()
    (root / "sub/back").symlink_to("..")

    for applet in ("ls", "dir", "vdir"):
        for flag in ("-1F", "-1p", "-1LF", "--file-type"):
            args = ["-1", flag, "."]
            expected = subprocess.check_output(["/usr/bin/" + applet, *args], cwd=root, timeout=5)
            result = subprocess.run([sys.argv[1], applet, *args], cwd=root,
                                    capture_output=True, timeout=5)
            assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result

    # Following directory links must stop at ancestors.
    result = subprocess.run([sys.argv[1], "ls", "-1LR", "."], cwd=root,
                            capture_output=True, timeout=5)
    assert result.returncode == 2 and b"already-listed directory" in result.stderr, result
