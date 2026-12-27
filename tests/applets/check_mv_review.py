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


# A backup must not rename over the source, even through another name for its parent.
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "dst~").write_bytes(b"new")
    (root / "dst").write_bytes(b"old")
    (root / "alias").symlink_to(".")
    result = subprocess.run([*binary, "-b", "alias/dst~", "dst"], cwd=root,
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr, result
    assert (root / "dst~").read_bytes() == b"new" and (root / "dst").read_bytes() == b"old"
    result = subprocess.run([*binary, "-bT", "dst", "alias/"], cwd=root,
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr, result
    assert os.readlink(root / "alias") == "." and (root / "dst").read_bytes() == b"old"
    assert not (root / "alias~").is_symlink()
    (root / "link").symlink_to("dst~")
    result = subprocess.run([*binary, "-b", "link", "dst"], cwd=root,
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr, result
    assert (root / "link").is_symlink() and (root / "link").read_bytes() == b"new"
    assert (root / "dst").read_bytes() == b"old"


# Linux runners normally offer a second writable filesystem for EXDEV.
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    shm = Path("/dev/shm")
    if (shm.is_dir() and os.access(shm, os.W_OK | os.X_OK)
            and shm.stat().st_dev != root.stat().st_dev):
        with tempfile.TemporaryDirectory(dir=shm) as other:
            src = root / "src"
            dst = Path(other) / "dst"
            src.write_bytes(b"source")
            dst.write_bytes(b"original")
            prior = dst.with_name("dst~")
            prior.write_bytes(b"previous")
            for options in (["--no-copy"], ["--no-copy", "-b"]):
                result = subprocess.run([*binary, *options, src, dst],
                                        capture_output=True, timeout=5)
                assert result.returncode == 1 and result.stderr, result
                assert src.read_bytes() == b"source" and dst.read_bytes() == b"original"
                assert prior.read_bytes() == b"previous"
                assert set(dst.parent.iterdir()) == {dst, prior}
            dst.unlink()
            result = subprocess.run([*binary, "--update=none", src, dst],
                                    capture_output=True, timeout=5)
            assert result.returncode == 0 and not result.stderr, result
            assert not src.exists() and dst.read_bytes() == b"source"
            assert set(dst.parent.iterdir()) == {dst, prior}

            # Replace the entry, without opening a link's referent for writing.
            for kind in ("symlink", "hardlink"):
                src.write_bytes(b"replacement")
                dst.unlink()
                if kind == "symlink":
                    dst.symlink_to(prior.name)
                else:
                    dst.hardlink_to(prior)
                result = subprocess.run([*binary, "--update=all", src, dst],
                                        capture_output=True, timeout=5)
                assert result.returncode == 0 and not result.stderr, result
                assert not src.exists() and prior.read_bytes() == b"previous"
                assert not dst.is_symlink() and dst.read_bytes() == b"replacement"

            src.mkdir()
            (src / "one").write_bytes(b"linked")
            (src / "two").hardlink_to(src / "one")
            result = subprocess.run([*binary, "--update=none", src, dst.parent],
                                    capture_output=True, timeout=5)
            assert result.returncode == 0 and not result.stderr, result
            copied = dst.parent / src.name
            assert not src.exists() and (copied / "one").samefile(copied / "two")

            # Delay backup until the copy is ready, so a failure keeps all three entries.
            os.mkfifo(src)
            result = subprocess.run([*binary, "-b", src, dst],
                                    capture_output=True, timeout=5)
            assert result.returncode == 1 and result.stderr, result
            assert src.is_fifo() and dst.read_bytes() == b"replacement"
            assert prior.read_bytes() == b"previous"
            assert set(dst.parent.iterdir()) == {dst, prior, copied}
            src.unlink()
            src.write_bytes(b"latest")
            result = subprocess.run([*binary, "-b", src, dst],
                                    capture_output=True, timeout=5)
            assert result.returncode == 0 and not result.stderr, result
            assert not src.exists() and dst.read_bytes() == b"latest"
            assert prior.read_bytes() == b"replacement"
            assert set(dst.parent.iterdir()) == {dst, prior, copied}
