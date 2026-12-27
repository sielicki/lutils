# SPDX-License-Identifier: Apache-2.0
"""Compare find depth limits with GNU find in a private directory tree."""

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
    tree = Path(work) / "nested/tree"
    (tree / "dir/sub").mkdir(parents=True)
    (tree / "dir/sub/leaf").touch()
    (tree / "dir/file").touch()
    (tree / "link").symlink_to("dir")

    check("nested/tree", "-mindepth", "0", "-maxdepth", "0")
    check("nested/tree", "-mindepth", "1", "-type", "d")
    check("nested/tree", "-maxdepth", "2", "-mindepth", "2", "-type", "f", "-print0")
    check("nested/tree", "-mindepth", "2", "-maxdepth", "1")
    check("-mindepth", "5", "-name", "leaf")
    check("nested/tree", "-mindepth", "-1", status=1)
    check("nested/tree", "-mindepth", status=1)
