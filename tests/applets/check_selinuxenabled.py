# SPDX-License-Identifier: Apache-2.0
"""Check silent status for the live system and an offline root."""
from pathlib import Path
import subprocess
import sys
import tempfile


def check(status, *args):
    p = subprocess.run([sys.argv[1], "selinuxenabled", *args], capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (status, b"", b""), p


enabled = any(Path(path).is_file() for path in ["/sys/fs/selinux/enforce", "/selinux/enforce"])
check(0 if enabled else 1)
with tempfile.TemporaryDirectory() as root:
    check(1, "--sysroot", root)
    Path(root, "sys/fs/selinux/enforce").mkdir(parents=True)
    check(1, "--sysroot", root)
