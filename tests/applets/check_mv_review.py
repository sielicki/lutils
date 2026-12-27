# SPDX-License-Identifier: Apache-2.0
"""Compare mv's same-file checks and resulting directory entries with GNU mv."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def move(command, args):
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        (root / "file").write_bytes(b"keep")
        (root / "link").symlink_to("file")
        (root / "other").symlink_to("file")
        (root / "dangling").symlink_to("absent")
        (root / "dest").mkdir()
        (root / "data").write_bytes(b"linked")
        (root / "dest/data").hardlink_to(root / "data")
        (root / "hard").hardlink_to(root / "data")
        (root / "alias").symlink_to("data")
        result = subprocess.run(
            [*command, *args], cwd=root, input=b"y\n", capture_output=True, timeout=5,
            env={**os.environ, "LC_ALL": "C"},
        )
        entries = {}
        for path in root.rglob("*"):
            if path.is_symlink():
                entries[path.relative_to(root)] = os.readlink(path)
            elif path.is_file():
                entries[path.relative_to(root)] = (path.read_bytes(), path.stat().st_nlink)
        return result.returncode, result.stdout, result.stderr, entries


binary = [sys.argv[1], "mv"]
for args in [
    ("file", "./file"),
    ("dangling", "dangling"),
    ("data", "dest"),
    ("-i", "data", "dest/data"),
    ("-u", "data", "dest/data"),
    ("-f", "link", "file"),
    ("alias", "data"),
    ("alias", "hard"),
    ("file", "link"),
    ("link", "other"),
    ("dangling", "file"),
]:
    expected = move(["mv"], args)
    actual = move(binary, args)
    assert actual == expected, (args, actual, expected)

# -n skips an occupied name before checking whether the entries alias.
for src, dst in [("link", "file"), ("data", "dest/data")]:
    status, out, err, entries = move(binary, ["-n", src, dst])
    assert (status, out, err) == (0, b"", b"")
    assert entries[Path("link")] == "file" and entries[Path("file")] == (b"keep", 1)
    assert entries[Path("data")] == entries[Path("dest/data")] == (b"linked", 3)
