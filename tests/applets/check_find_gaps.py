# SPDX-License-Identifier: Apache-2.0
"""Compare find's physical and logical symlink traversal with GNU find."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args, status=0):
    def run(*command):
        return subprocess.run([*command, *args], cwd=work, capture_output=True, timeout=5)

    expected = run("find")
    actual = run(sys.argv[1], "find")
    assert expected.returncode == actual.returncode == status, (expected, actual)
    assert expected.stdout == actual.stdout, (expected, actual)
    assert bool(expected.stderr) == bool(actual.stderr) == bool(status), (expected, actual)


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "dir").mkdir()
    (root / "dir/leaf").touch()
    (root / "alias").symlink_to("dir/leaf")
    (root / "first").symlink_to("dir")
    (root / "second").symlink_to("dir")
    (root / "broken").symlink_to("missing")

    check("-L", ".", "-type", "f", "-name", "alias")
    check("-L", "-type", "l")
    check("-L", "first", "-type", "f", "-empty")
    check("-L", ".", "-mindepth", "2", "-maxdepth", "2", "-type", "f", "-print0")
    check("-L", ".", "-maxdepth", "1", "-type", "d")
    check("-L", "-P", ".", "-type", "l")
    check(".", "-type", "f")

    (root / "dir/back").symlink_to("..")
    check("-L", ".", "-print", status=1)
    check("-L", ".", "-mindepth", "3", status=1)
