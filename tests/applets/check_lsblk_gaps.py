# SPDX-License-Identifier: Apache-2.0
"""Check lsblk path lookup diagnostics against disposable files and symlinks."""

from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    (root / "image").write_bytes(b"data")
    (root / "alias").symlink_to("image")
    (root / "dangling").symlink_to("missing")
    (root / "cycle").symlink_to("cycle")
    long_name = "x" * 256
    result = subprocess.run(
        [sys.argv[1], "lsblk", "image", "dangling", "alias", "image/part", "cycle", long_name],
        cwd=root, capture_output=True, text=True, timeout=15,
    )
    assert (result.returncode, result.stdout, result.stderr) == (
        32, "",
        "lsblk: image: not a block device\n"
        "lsblk: dangling: No such file or directory\n"
        "lsblk: alias: not a block device\n"
        "lsblk: image/part: Not a directory\n"
        "lsblk: cycle: Too many levels of symbolic links\n"
        f"lsblk: {long_name}: File name too long\n",
    ), result
