# SPDX-License-Identifier: Apache-2.0
"""Read the actual kernel setting and reject a corrupt offline setting."""
from pathlib import Path
import subprocess
import sys
import tempfile


expected = b"Disabled\n"
for path in [Path("/sys/fs/selinux/enforce"), Path("/selinux/enforce")]:
    if path.exists():
        expected = {b"0": b"Permissive\n", b"1": b"Enforcing\n"}[path.read_bytes().strip()]
        break
cmd = [sys.argv[1], "getenforce"]
p = subprocess.run(cmd, capture_output=True, timeout=5)
assert (p.returncode, p.stdout, p.stderr) == (0, expected, b""), p
with tempfile.TemporaryDirectory() as root:
    control = Path(root, "sys/fs/selinux/enforce")
    control.parent.mkdir(parents=True)
    control.write_text("9")
    p = subprocess.run([*cmd, "--sysroot", root], capture_output=True, timeout=5)
    assert p.returncode == 1 and not p.stdout and p.stderr, p
