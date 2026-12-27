# SPDX-License-Identifier: Apache-2.0
"""Check replacement safety, including destination changes during confirmation."""

from contextlib import contextmanager
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile


CP = [sys.argv[1], "cp"]


def run(root, *args, success=True):
    result = subprocess.run([*CP, *args], cwd=root, input=b"", capture_output=True, timeout=5)
    assert result.returncode == (0 if success else 1), result
    assert not result.stdout and bool(result.stderr) != success, result
    assert not list(root.glob(".lutils-cp-*"))


@contextmanager
def swap_during_prompt(root, *flags):
    with subprocess.Popen([*CP, "-i", *flags, "src", "dst"], cwd=root, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        try:
            assert select.select([proc.stderr], [], [], 5)[0]
            assert b"overwrite" in os.read(proc.stderr.fileno(), 4096)
            yield
            out, err = proc.communicate(b"y\n", timeout=5)
            assert proc.returncode == 1 and not out and b"changed" in err, (out, err)
        finally:
            if proc.poll() is None:
                proc.kill()
    assert not list(root.glob(".lutils-cp-*"))


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    src, dst, alias = root / "src", root / "dst", root / "alias"
    src.write_bytes(b"data")
    dst.write_bytes(b"old")
    alias.hardlink_to(dst)
    run(root, "-f", src, dst)
    assert alias.samefile(dst) and alias.read_bytes() == b"data"
    dst.write_bytes(b"old")
    dst.chmod(0o444)
    if not os.access(dst, os.W_OK):
        run(root, "--force", src, dst)
        assert not alias.samefile(dst) and alias.read_bytes() == b"old"
        assert dst.read_bytes() == b"data"
    dst.unlink()
    dst.symlink_to("missing")
    run(root, "-f", src, dst, success=False)
    assert dst.is_symlink() and not dst.exists()
    run(root, "--remove-destination", src, dst)
    assert not dst.is_symlink() and dst.read_bytes() == b"data" and not (root / "missing").exists()
    dst.unlink()
    dst.symlink_to("src")
    run(root, "--remove-destination", src, dst)
    assert not dst.is_symlink() and not src.samefile(dst) and dst.read_bytes() == b"data"


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    src, dst = root / "src", root / "dst"
    src.write_bytes(b"original")
    dst.hardlink_to(src)
    (root / "parent").symlink_to(".")
    (root / "ref").symlink_to("src")
    for flag in ("-f", "--remove-destination", "-b"):
        run(root, flag, "src", "parent/src", success=False)
        run(root, flag, "ref", "src", success=False)
        assert src.samefile(dst) and src.read_bytes() == b"original"
        assert not (root / "src~").exists()
    run(root, "-l", "--remove-destination", "./ref", "ref", success=False)
    assert (root / "ref").is_symlink() and os.readlink(root / "ref") == "src"
    run(root, "-f", "src", "dst", success=False)
    run(root, "-b", "src", "dst")
    assert src.samefile(root / "dst~") and not src.samefile(dst)
    assert src.read_bytes() == dst.read_bytes() == b"original"
    # A backup must not destroy the input, even through an alias of its parent.
    dst.write_bytes(b"keep")
    run(root, "-b", "parent/dst~", "dst", success=False)
    assert src.samefile(root / "dst~") and dst.read_bytes() == b"keep"
    run(root, "-b", "--update=none", "src", "dst", success=False)
    assert dst.read_bytes() == b"keep"


for flag in ("--remove-destination", "-b"):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        src, dst, old = root / "src", root / "dst", root / "old"
        src.write_bytes(b"source")
        dst.write_bytes(b"destination")
        with swap_during_prompt(root, flag):
            dst.rename(old)
            dst.hardlink_to(src)
        assert dst.samefile(src) and src.read_bytes() == b"source"
        assert old.read_bytes() == b"destination"
        assert sorted(path.name for path in root.iterdir()) == ["dst", "old", "src"]


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    src, dst, old = root / "src", root / "dst", root / "old"
    src.write_bytes(b"source")
    dst.write_bytes(b"destination")
    with swap_during_prompt(root, "-f"):
        dst.rename(old)
        src.rename(dst)
        old.rename(src)
    assert src.read_bytes() == b"destination" and dst.read_bytes() == b"source"


for flag in ("-b", "-lb"):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        src, dst, saved = root / "src", root / "dst", root / "dst~"
        src.write_bytes(b"source")
        dst.write_bytes(b"destination")
        with swap_during_prompt(root, flag):
            src.rename(saved)
            src.write_bytes(b"other")
        assert dst.read_bytes() == b"destination" and src.read_bytes() == b"other"
        assert saved.read_bytes() == b"source"


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    for directory in ("a", "b", "out"):
        (root / directory).mkdir()
    (root / "a/x").write_bytes(b"first")
    (root / "a/y").hardlink_to(root / "a/x")
    (root / "b/x").write_bytes(b"second")
    run(root, "-ab", "a/x", "b/x", "a/y", "out")
    assert (root / "out/x").read_bytes() == b"second"
    assert (root / "out/x~").read_bytes() == (root / "out/y").read_bytes() == b"first"
    assert not (root / "out/y").samefile(root / "out/x")
    (root / "second").mkdir()
    run(root, "-a", "--update=all", "a/x", "b/x", "a/y", "second")
    assert (root / "second/x").read_bytes() == b"second"
    assert (root / "second/y").read_bytes() == b"first"
