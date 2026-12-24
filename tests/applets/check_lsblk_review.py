"""Check lsblk's all-missing and partially matched device lists."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*command):
    result = subprocess.run(command, cwd=directory, capture_output=True, text=True, timeout=15)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as directory:
    for args in [("missing-device",), ("-bn", "/dev/null", "absent", "/dev/null")]:
        expected = run("lsblk", *args)
        actual = run(sys.argv[1], "lsblk", *args)
        assert actual == expected, (args, actual, expected)

    # lutils accepts names in /proc even when the corresponding node is unavailable.
    major, minor, blocks, name = next(
        line.split() for line in Path("/proc/partitions").read_text().splitlines()[1:]
        if line.strip()
    )
    actual = run(sys.argv[1], "lsblk", "absent", f"/dev/{name}", "/dev/null")
    assert actual == (
        64,
        f"NAME MAJ:MIN SIZE_KiB\n{name} {major}:{minor} {blocks}\n",
        "lsblk: absent: not a block device\nlsblk: /dev/null: not a block device\n",
    ), actual
