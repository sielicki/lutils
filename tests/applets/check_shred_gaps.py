# SPDX-License-Identifier: Apache-2.0
"""Compare default and exact overwrite lengths with GNU shred on scratch files."""

from pathlib import Path
import subprocess
import sys
import tempfile


def overwrite(command, target, size, args):
    target.write_bytes(b"x" * size)
    inode = target.stat().st_ino
    result = subprocess.run([*command, *args, target], capture_output=True, timeout=10)
    assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), result
    assert target.stat().st_ino == inode
    return target.read_bytes()


with tempfile.TemporaryDirectory() as work:
    reference = Path(work, "reference")
    actual = Path(work, "actual")
    reference.touch()
    block = reference.stat().st_blksize
    for size, args in [
        (4, ["-n", "1", "-z"]),
        (0, ["-n", "0", "-z"]),
        (block, ["-n", "0", "-z"]),
        (block + 1, ["-n", "0", "-z"]),
        (65537, ["-n", "2", "-z"]),
        (4, ["-n", "0"]),
        (4, ["-x", "-n", "1", "-z"]),
        (block + 1, ["--iterations=0", "--zero", "--exact"]),
    ]:
        expected = overwrite(["shred"], reference, size, args)
        observed = overwrite([sys.argv[1], "shred"], actual, size, args)
        assert observed == expected, (size, args, len(observed), len(expected))
