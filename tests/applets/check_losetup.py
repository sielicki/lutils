# SPDX-License-Identifier: Apache-2.0
"""Check sysfs reports and reject operations that would change devices."""
from pathlib import Path
import subprocess
import sys
import tempfile


cmd = [sys.argv[1], "losetup"]
devices = [d for d in Path("/sys/block").glob("loop*") if d.name[4:].isdigit()]
expected = []
for device in sorted(devices, key=lambda d: int(d.name[4:])):
    try:
        path = (device / "loop/backing_file").read_text().removesuffix("\n")
        offset = int((device / "loop/offset").read_text())
    except FileNotFoundError:
        continue
    expected.append(f"/dev/{device.name}: {offset} {path}\n")
p = subprocess.run([*cmd, "-a"], capture_output=True, text=True, timeout=5)
assert (p.returncode, p.stdout, p.stderr) == (0, "".join(expected), ""), p

with tempfile.TemporaryDirectory() as root:
    for args in [["/dev/loop0"], ["-d", "/dev/loop0"], ["-a", "/dev/loop0"]]:
        p = subprocess.run([*cmd, "--sysroot", root, *args], capture_output=True, timeout=5)
        assert p.returncode == 1 and not p.stdout and p.stderr, p
