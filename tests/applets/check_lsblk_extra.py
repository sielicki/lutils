# SPDX-License-Identifier: Apache-2.0
"""Check lsblk header suppression against a device reported by Linux."""
from pathlib import Path
import subprocess
import sys


def run(*args, code=0):
    result = subprocess.run(
        [sys.argv[1], "lsblk", *args], capture_output=True, text=True, timeout=15
    )
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout, result.stderr


major, minor, blocks, name = next(
    line.split() for line in Path("/proc/partitions").read_text().splitlines()[1:]
    if line.strip()
)
row = f"{name} {major}:{minor} {blocks}\n"
byte_row = f"{name} {major}:{minor} {int(blocks) * 1024}\n"
assert run(name) == ("NAME MAJ:MIN SIZE_KiB\n" + row, "")
assert run("-n", name) == (row, "")
assert run("--noheadings", f"/dev/{name}") == (row, "")
assert run("-bn", name) == (byte_row, "")
assert run("-b", "--noheadings", name) == (byte_row, "")
assert run("-n", "missing-device", code=32) == (
    "", "lsblk: missing-device: No such file or directory\n"
)
