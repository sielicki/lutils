# SPDX-License-Identifier: Apache-2.0
"""Read-only fdisk size queries for regular images without partition tables."""

from pathlib import Path
import subprocess
import sys
import tempfile


def fdisk(*args, code=0):
    result = subprocess.run(
        [sys.argv[1], "fdisk", *args], capture_output=True, text=True, timeout=10
    )
    assert result.returncode == code, (args, result)
    assert bool(result.stderr) == bool(code), (args, result)
    return result.stdout


with tempfile.TemporaryDirectory() as directory:
    image = Path(directory) / "disk.img"
    contents = b"x" * (3 * 1024 + 1023)
    image.write_bytes(contents)
    small = Path(directory) / "small.img"
    small.write_bytes(b"y" * 512)

    assert fdisk("-s", image) == "3\n"
    assert fdisk("--getsz", small, image) == f"{small}: 0\n{image}: 3\n"
    assert fdisk("-s", code=1) == ""
    assert fdisk("--getsz", directory, code=1) == ""
    assert fdisk("-s", Path(directory) / "missing", code=1) == ""
    assert image.read_bytes() == contents
    assert small.read_bytes() == b"y" * 512
