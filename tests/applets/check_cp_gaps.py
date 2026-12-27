# SPDX-License-Identifier: Apache-2.0
"""Check cp's choice of source link or referent on disposable trees."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(command, root):
    def cp(*args, status=0):
        result = subprocess.run(
            [*command, *args], cwd=root, input=b"", capture_output=True, timeout=5,
        )
        assert result.returncode == status and not result.stdout, result
        assert bool(result.stderr) == bool(status), result

    data = root / "source"
    data.write_bytes(b"contents\0")
    (root / "alias").symlink_to("./source")
    for flag in ("-P", "--no-dereference", "-LP"):
        cp(flag, "alias", "link")
        assert os.readlink(root / "link") == "./source"
        (root / "link").unlink()
    for flags in ([], ["-L"], ["--dereference"], ["-PL"]):
        cp(*flags, "alias", "file")
        assert not (root / "file").is_symlink()
        assert (root / "file").read_bytes() == b"contents\0"

    raw = b"absent/" * 50 + b"\xff"
    os.symlink(raw, root / "dangling")
    cp("-P", "dangling", "file")
    assert os.readlink(os.fsencode(root / "file")) == raw
    cp("-L", "dangling", "missing", status=1)
    assert not os.path.lexists(root / "missing")
    cp("-L", "alias", "source", status=1)
    cp("-P", "alias", "./alias", status=1)
    assert data.read_bytes() == b"contents\0"

    (root / "tree/sub").mkdir(parents=True)
    (root / "tree/sub/leaf").write_bytes(b"leaf")
    (root / "tree/other").symlink_to("sub")
    (root / "tree/back").symlink_to(".")
    cp("-R", "tree", "physical")
    assert os.readlink(root / "physical/back") == "."
    cp("-RL", "tree", "logical", status=1)
    assert not (root / "logical/back/back").exists()
    assert not (root / "logical/other").is_symlink()
    assert (root / "logical/other/leaf").read_bytes() == b"leaf"

    if command[0] == sys.argv[1]:
        # GNU releases differ on the exit status for a skipped -n copy.
        cp("-Pn", "alias", "file")
        cp("-Pi", "alias", "file", status=1)
        os.utime(root / "alias", (1000, 1000), follow_symlinks=False)
        cp("-Pu", "alias", "file")
        assert os.readlink(os.fsencode(root / "file")) == raw
        cp("-Ln", "alias", "source")
        cp("-P", "alias", "source", status=1)
        assert not data.is_symlink() and data.read_bytes() == b"contents\0"
        (root / "outside").mkdir()
        (root / "dest").mkdir()
        (root / "dest/tree").symlink_to("../outside")
        cp("-RP", "tree", "dest", status=1)
        assert not list((root / "outside").iterdir())


for binary in (["cp"], [sys.argv[1], "cp"]):
    with tempfile.TemporaryDirectory() as work:
        check(binary, Path(work))
