# SPDX-License-Identifier: Apache-2.0
"""Check legacy mount reads, malformed booleans and path traversal."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as root:
    cmd = [sys.argv[1], "getsebool", "--sysroot", root]
    booleans = Path(root, "selinux", "booleans")
    booleans.mkdir(parents=True)
    (booleans.parent / "outside").write_text("1 1")
    (booleans / "good").write_text("0 1")
    (booleans / "bad").write_text("0 2")
    p = subprocess.run([*cmd, "good"], capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (0, b"good --> off pending: on\n", b""), p
    for args in [[], ["missing"], ["bad"], ["../outside"], ["-a", "good"]]:
        p = subprocess.run([*cmd, *args], capture_output=True, timeout=5)
        assert p.returncode == 1 and not p.stdout and p.stderr, p
    assert (booleans / "good").read_bytes() == b"0 1"
