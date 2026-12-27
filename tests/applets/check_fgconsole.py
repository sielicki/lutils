# SPDX-License-Identifier: Apache-2.0
"""Check the kernel's active VT where available, plus malformed sysfs."""
from pathlib import Path
import subprocess
import sys
import tempfile


cmd = [sys.argv[1], "fgconsole"]
active = Path("/sys/class/tty/tty0/active")
p = subprocess.run(cmd, capture_output=True, timeout=5)
if active.exists():
    tty = int(active.read_text().strip().removeprefix("tty"))
    assert (p.returncode, p.stdout, p.stderr) == (0, f"{tty}\n".encode(), b""), p
else:
    assert p.returncode == 1 and not p.stdout and p.stderr, p

with tempfile.TemporaryDirectory() as root:
    path = Path(root) / active.relative_to("/")
    path.parent.mkdir(parents=True)
    for name in ["tty0", "ttyS1", "abc12", ""]:
        path.write_text(name)
        p = subprocess.run([*cmd, "--sysroot", root], capture_output=True, timeout=5)
        assert p.returncode == 1 and not p.stdout and p.stderr, p
