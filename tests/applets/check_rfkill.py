# SPDX-License-Identifier: Apache-2.0
"""Read an offline radio and verify invalid states and write requests fail."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as root:
    radio = Path(root, "sys/class/rfkill/rfkill0")
    radio.mkdir(parents=True)
    cmd = [sys.argv[1], "rfkill", "--sysroot", root]
    for field, value in {"name": "radio", "type": "fm", "soft": "0", "hard": "0"}.items():
        (radio / field).write_text(value)
    p = subprocess.run([*cmd, "list", "0"], capture_output=True, timeout=5, check=True)
    assert p.stdout.count(b"blocked: no") == 2 and not p.stderr, p
    (radio / "hard").write_text("2")
    for args in [("list",), ("list", "bad-type"), ("block", "0"), ("unblock", "all")]:
        p = subprocess.run([*cmd, *args], capture_output=True, timeout=5)
        assert p.returncode == 1 and not p.stdout and p.stderr, p
    assert (radio / "hard").read_text() == "2"
    assert (radio / "soft").read_text() == "0"
