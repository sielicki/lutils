# SPDX-License-Identifier: Apache-2.0
"""Compare status with kernel state and exercise a legacy mount."""
from pathlib import Path
import subprocess
import sys
import tempfile


def status(*args):
    p = subprocess.run([sys.argv[1], "sestatus", *args], capture_output=True,
                       text=True, timeout=5, check=True)
    assert not p.stderr, p
    return {key: value.strip() for key, value in
            (line.split(":", 1) for line in p.stdout.splitlines())}


actual = status()
for mount in (Path("/sys/fs/selinux"), Path("/selinux")):
    enforce = mount / "enforce"
    if enforce.exists():
        assert actual["SELinux status"] == "enabled"
        assert actual["SELinuxfs mount"] == str(mount)
        assert actual["Current mode"] == {"0": "permissive", "1": "enforcing"}[
            enforce.read_text().strip()]
        break
else:
    assert actual == {"SELinux status": "disabled"}

with tempfile.TemporaryDirectory() as root:
    legacy = Path(root, "selinux")
    legacy.mkdir()
    (legacy / "enforce").write_text("0")
    assert status("--sysroot", root) == {
        "SELinux status": "enabled", "SELinuxfs mount": "/selinux", "Current mode": "permissive"}
