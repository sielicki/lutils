# SPDX-License-Identifier: Apache-2.0
"""Exercise cp's existing-file decisions on isolated trees with hard links."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(command, root):
    def cp(*args, status=0):
        result = subprocess.run(
            [*command, *args], cwd=root, input=b"y\n", capture_output=True, timeout=5,
        )
        assert result.returncode == status and not result.stdout, result
        if status:
            assert b"same file" in result.stderr and b"overwrite" not in result.stderr, result
        else:
            assert not result.stderr, result

    source = root / "tree/inner/data"
    target = root / "dest/tree/inner/data"
    source.parent.mkdir(parents=True)
    target.parent.mkdir(parents=True)
    source.write_bytes(b"keep\0me")
    target.hardlink_to(source)
    for flag in ([], ["-i"], ["-u"]):
        cp(*flag, source, target, status=1)
        assert source.samefile(target) and source.read_bytes() == b"keep\0me"

    (root / "tree/sibling").write_bytes(b"copy")
    cp("-R", "tree", "dest", status=1)
    assert source.samefile(target) and source.read_bytes() == b"keep\0me"
    assert (root / "dest/tree/sibling").read_bytes() == b"copy"

    target.unlink()
    target.symlink_to("absent")
    dangling = subprocess.run([*command, source, target], cwd=root, capture_output=True, timeout=5)
    assert dangling.returncode == 1 and dangling.stderr and not dangling.stdout, dangling
    assert target.is_symlink() and not target.exists()
    target.unlink()
    target.write_bytes(b"longer destination")
    other = root / "other"
    other.hardlink_to(target)
    stamp = 1_600_000_000_500_000_000
    os.utime(source, ns=(stamp, stamp))
    os.utime(target, ns=(stamp, stamp + 100))
    cp("-iu", source, target)
    assert target.read_bytes() == b"longer destination"
    os.utime(target, ns=(stamp, stamp))
    cp("--update", source, target)
    assert target.read_bytes() == b"longer destination"
    os.utime(target, ns=(stamp, stamp - 100))
    (root / "tree/fresh").write_bytes(b"new")
    cp("-Ru", "tree", "dest")
    assert other.samefile(target) and other.read_bytes() == b"keep\0me"
    assert (root / "dest/tree/fresh").read_bytes() == b"new"


for binary in (["cp"], [sys.argv[1], "cp"]):
    with tempfile.TemporaryDirectory() as work:
        check(binary, Path(work))
