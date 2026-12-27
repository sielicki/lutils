# SPDX-License-Identifier: Apache-2.0
"""Check ln target spelling and exclusive creation in an isolated directory."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def ln(*args, status=0, **env):
    result = subprocess.run([sys.argv[1], "ln", *args], cwd=root,
                            env=os.environ | env, capture_output=True, timeout=5)
    assert result.returncode == status, (args, result)
    assert not result.stdout


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    source = root / "input"
    source.write_bytes(b"keep")
    (root / "links").mkdir()
    ln("-s", ".././input", "links")
    alias = root / "links/input"
    assert os.readlink(alias) == ".././input"
    assert alias.read_bytes() == b"keep"

    ln("--symbolic", "not/here")
    dangling = root / "here"
    assert os.readlink(dangling) == "not/here" and not dangling.exists()
    ln("-s", "replacement", "here", status=1)
    assert os.readlink(dangling) == "not/here"

    ln("-s", "replacement", "input", status=1)
    assert not source.is_symlink() and source.read_bytes() == b"keep"
    ln("-s", "replacement", "links/input", status=1)
    assert os.readlink(alias) == ".././input"

    ln("-s", "--", "--symbolic", "literal")
    assert os.readlink(root / "literal") == "--symbolic"
    (root / "-s").touch()
    ln("--", "-s", "hard")
    assert not (root / "hard").is_symlink()
    assert (root / "hard").samefile(root / "-s")

    # A failed replacement must leave the original data and directory intact.
    ln("-sf", "input", "input", status=1)
    ln("-f", "missing", "input", status=1)
    ln("-r", "input", "bad", status=1)
    ln("-sfT", "input", "links", status=1)
    assert source.read_bytes() == b"keep" and not source.is_symlink()
    assert not (root / "bad").exists()
    assert list((root / "links").iterdir()) == [alias]

    # Both the new hard link and the backup must retain the original inodes.
    dest = root / "dest"
    dest.write_bytes(b"old")
    old_inode = dest.stat().st_ino
    ln("-b", "input", "dest", SIMPLE_BACKUP_SUFFIX=".previous", VERSION_CONTROL="simple")
    assert dest.samefile(source)
    assert (root / "dest.previous").stat().st_ino == old_inode
    ln("-sb", "missing", "dest", VERSION_CONTROL="numbered")
    assert os.readlink(dest) == "missing" and (root / "dest.~1~").samefile(source)

    # Reject collisions before renaming the destination or an older backup.
    prior = root / "links/out~"
    prior.write_bytes(b"prior")
    out = root / "links/out"
    out.write_bytes(b"old")
    ln("-sb", "out~", "links/out", status=1)
    ln("-b", "./links/out~", "links/out", status=1)
    ln("-b", "links/out", "links/out", status=1)
    ln("--backup=invalid", "input", "links/out", status=1)
    (root / "links/out.bak").mkdir()
    ln("-S.bak", "input", "links/out", status=1)
    assert out.read_bytes() == b"old" and prior.read_bytes() == b"prior"
    assert (root / "links/out.bak").is_dir()

    # Resolving a source must not hide its original spelling from collision checks.
    (root / "dst~").symlink_to("input")
    (root / "dst").write_bytes(b"old")
    for opts in ("-Lb", "-srb"):
        ln(opts, "dst~", "dst", status=1)
        assert os.readlink(root / "dst~") == "input"
        assert (root / "dst").read_bytes() == b"old"
    assert not list(root.rglob(".lutils-ln-*"))
