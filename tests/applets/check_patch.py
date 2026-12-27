# SPDX-License-Identifier: Apache-2.0
"""A failed patch must leave the entire tree untouched, including earlier hunks."""
from pathlib import Path
import subprocess
import sys
import tempfile


header = b"--- old\n+++ text\n"
change = b"@@ -1 +1 @@\n-old\n+new\n"
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "text")
    original = b"old\n"
    path.write_bytes(original)
    link = Path(tmp, "link")
    link.symlink_to(tmp, target_is_directory=True)
    for args, patch in (
        ([], header + change),
        (["--dry-run"], header),
        (["--dry-run"], header + change[:-5]),
        (["--dry-run"], header + change.replace(b"-old", b"-bad")),
        (["--dry-run"], header + change.replace(b"+1", b"+2")),
        (["--dry-run"], header + change * 2),
        (["--dry-run"], header.replace(b"text", b"../text") + change),
        (["--dry-run", "-p0"], header.replace(b"text", b"link/text") + change),
    ):
        result = subprocess.run([sys.argv[1], "patch", *args], cwd=tmp, input=patch,
                                capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert set(Path(tmp).iterdir()) == {path, link} and path.read_bytes() == original


def edit(name):
    return f"--- {name}\n+++ {name}\n".encode() + change


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    work = root / "work"
    work.mkdir()
    target = work / "text"
    target.write_bytes(b"old\nend\n")
    target.chmod(0o751)
    inode = target.stat().st_ino
    outside = root / "text"
    outside.write_bytes(original)
    (work / "parent").symlink_to(root, target_is_directory=True)
    (work / "leaf").symlink_to(outside)
    (work / "dangling").symlink_to(root / "missing")
    creation = b"--- /dev/null\n+++ text\n@@ -0,0 +1 @@\n+new\n"
    valid = edit("text")
    for args, patch in (
        ([], valid + b"@@ -2 +2 @@\n-wrong\n+later\n"),
        ([], valid + b"@@ -2 +2 @@\n-end\n"),
        ([], valid + edit("other")),
        ([], valid.replace(b"-old", b"-bad")),
        ([], valid.replace(b"+1 @@", b"+2 @@")),
        ([], valid[:-1]),
        ([], creation),
        ([], creation.replace(b"text", b"dangling")),
        ([], creation.replace(b"text", b"new")[:-2]),
        (["-p1"], creation.replace(b"text", b'"b/quoted"')),
        ([], creation.replace(b"text", b"hidden\r")),
        ([], edit("leaf")),
        (["-f"], edit("leaf")),
        (["-N", "-p1"], edit("../text")),
        (["-p0"], edit("parent/text")),
        (["parent/text"], valid),
        (["../text"], valid),
        (["-p1"], edit("../text")),
        ([], edit(outside)),
        ([], valid.replace(b"--- text", b"--- ../text")),
    ):
        result = subprocess.run([sys.argv[1], "patch", *args], cwd=work, input=patch,
                                capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert target.stat().st_ino == inode and target.read_bytes() == b"old\nend\n"
        assert target.stat().st_mode & 0o777 == 0o751
        assert outside.read_bytes() == original
        assert set(root.iterdir()) == {work, outside}
        assert {p.name for p in work.iterdir()} == {"text", "parent", "leaf", "dangling"}
        assert all((work / name).is_symlink() for name in ("parent", "leaf", "dangling"))

    # Editing a name must not truncate a second hard link to the original file.
    alias = work / "alias"
    alias.hardlink_to(target)
    result = subprocess.run([sys.argv[1], "patch"], cwd=work, input=valid,
                            capture_output=True, timeout=5)
    assert result.returncode == 0 and result.stdout == b"patching file text\n" and not result.stderr, result
    assert target.read_bytes() == b"new\nend\n" and target.stat().st_mode & 0o777 == 0o751
    assert alias.read_bytes() == b"old\nend\n" and alias.stat().st_ino == inode


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "text")
    original = b"one\nadded\ntwo\ngap\nlast\n"
    path.write_bytes(original)
    inode = path.stat().st_ino
    inserted = b"--- text\n+++ text\n@@ -1,2 +1,3 @@\n one\n+added\n two\n"
    for flags, diff, status in (
        (["-N"], inserted, 0),
        (["-f"], inserted, 1),
        (["-N"], inserted.replace(b" two", b" wrong"), 1),
        (["-N"], inserted + b"@@ -4 +5 @@\n-wrong\n+done\n", 1),
        (["-N"], inserted + b"@@ -4 +5 @@\n-last\n", 1),
        (["-f"], inserted + b"@@ -4 +5 @@\n-last\n+done\n", 1),
    ):
        result = subprocess.run([sys.argv[1], "patch", *flags], cwd=tmp, input=diff,
                                capture_output=True, timeout=5)
        assert result.returncode == status, result
        assert path.read_bytes() == original and path.stat().st_ino == inode
        assert list(Path(tmp).iterdir()) == [path]
