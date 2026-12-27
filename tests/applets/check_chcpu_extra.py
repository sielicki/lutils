# SPDX-License-Identifier: Apache-2.0
"""Exercise chcpu's attached long options only in a temporary sysroot."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(root, *args, code=0):
    result = subprocess.run(
        [sys.argv[1], "chcpu", f"--sysroot={root}", *args],
        capture_output=True, text=True, timeout=15,
    )
    assert result.returncode == code, (args, result)
    return result.stdout


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory) / "root=fixture"
    base = root / "sys/devices/system/cpu"
    (base / "cpu1").mkdir(parents=True)
    (base / "present").write_text("0-1\n")
    (base / "online").write_text("0\n")
    control = base / "cpu1/online"
    control.write_text("0\n")

    assert run(root, "--list") == "CPU STATE\n0 online\n1 offline\n"
    for bad in ("", "1,0", "1=0", "2"):
        run(root, f"--enable={bad}", code=1)
    run(root, "--enable=1", "0", code=1)
    assert control.read_text() == "0\n"
    assert run(root, "--enable=1") == "CPU 1 enabled\n"
    assert control.read_text() == "1\n"
