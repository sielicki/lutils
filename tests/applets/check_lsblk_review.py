# SPDX-License-Identifier: Apache-2.0
"""Check lsblk's all-missing and partially matched device lists."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*command):
    result = subprocess.run(command, cwd=directory, capture_output=True, text=True, timeout=15)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as directory:
    # Ubuntu 24.04's util-linux 2.39 agrees with the pinned 2.42 for existing
    # non-devices, but only 2.42 reports the reason for a failed stat.
    for args in [(".",), ("-bn", "/dev/null", ".", "/dev/null")]:
        expected = run("lsblk", *args)
        actual = run(sys.argv[1], "lsblk", *args)
        assert actual == expected, (args, actual, expected)

    assert run(sys.argv[1], "lsblk", "missing-device") == (
        32, "", "lsblk: missing-device: No such file or directory\n"
    )
    assert run(sys.argv[1], "lsblk", "-bn", "/dev/null", "absent", "/dev/null") == (
        32, "",
        "lsblk: /dev/null: not a block device\n"
        "lsblk: absent: No such file or directory\n"
        "lsblk: /dev/null: not a block device\n",
    )

    # lutils accepts names in /proc even when the corresponding node is unavailable.
    major, minor, blocks, name = next(
        line.split() for line in Path("/proc/partitions").read_text().splitlines()[1:]
        if line.strip()
    )
    actual = run(sys.argv[1], "lsblk", "absent", f"/dev/{name}", "/dev/null")
    assert actual == (
        64,
        f"NAME MAJ:MIN SIZE_KiB\n{name} {major}:{minor} {blocks}\n",
        "lsblk: absent: No such file or directory\nlsblk: /dev/null: not a block device\n",
    ), actual
