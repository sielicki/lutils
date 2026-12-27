# SPDX-License-Identifier: Apache-2.0
"""Compare raw Linux attributes and ACLs and exercise open-descriptor identity."""
import os
from pathlib import Path
import resource
import select
import stat
import struct
import subprocess
import sys
import tempfile

ACCESS = "system.posix_acl_access"
DEFAULT = "system.posix_acl_default"
KEY = b"user.raw-\xff"
VALUE = b"payload\x00\xff"
LOCAL = [sys.argv[1], "cp"]


def acl(uid, owner=6):
    # The mask hides execute permission from the named user.
    absent = 0xffffffff
    entries = [(1, owner, absent), (2, 5, uid), (4, 0, absent), (16, 4, absent), (32, 0, absent)]
    return struct.pack("<I", 2) + b"".join(struct.pack("<HHI", *e) for e in entries)


def snapshot(path):
    keys = (ACCESS, DEFAULT, "user.empty", "user.extra", os.fsdecode(KEY))
    return stat.S_IMODE(path.stat().st_mode), {
        key: os.getxattr(path, key) for key in os.listxattr(path) if key in keys
    }


def copy(command, root, *flags):
    result = subprocess.run([*command, *flags, "src", "dst"], cwd=root, capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), (flags, result)


def compare_copy(case, expected, actual, absent_acl=None):
    mode, attrs = expected
    if absent_acl:
        # GNU cp can leave a named ACL on an overwritten file even though
        # the source has none. Its mask can grant access to the old user.
        # Require absence here and compare all remaining metadata with GNU.
        assert absent_acl not in actual[1], (case, "stale ACL", actual)
        attrs = {key: value for key, value in attrs.items() if key != absent_acl}
    assert (mode, attrs) == actual, (case, expected, actual)


def file_case(command, flags, overwrite, with_acl):
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = Path(tmp, "src"), Path(tmp, "dst")
        src.write_bytes(b"new")
        src.chmod(0o640)
        if with_acl:
            os.setxattr(src, ACCESS, acl(12345))
        os.setxattr(src, KEY, VALUE)
        os.setxattr(src, "user.empty", b"")
        if overwrite:
            dst.write_bytes(b"previous")
            os.setxattr(dst, KEY, b"stale")
            os.setxattr(dst, "user.extra", b"keep")
            os.setxattr(dst, ACCESS, acl(12346))
        copy(command, tmp, *flags)
        assert dst.read_bytes() == b"new"
        return snapshot(dst)


for flags, preserve_mode in (
    (("-a",), True), (("-p",), True), (("--preserve=mode",), True), (("--preserve=all",), True),
    (("--preserve=xattr",), False), (("-a", "--no-preserve=xattr"), True),
    (("-a", "--no-preserve=mode"), False),
):
    for overwrite, with_acl in ((False, True), (True, True), (True, False), (False, False)):
        expected = file_case(["cp"], flags, overwrite, with_acl)
        actual = file_case(LOCAL, flags, overwrite, with_acl)
        compare_copy((flags, overwrite, with_acl), expected, actual,
                     ACCESS if preserve_mode and not with_acl else None)


def tree_case(command, with_default):
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = Path(tmp, "src"), Path(tmp, "dst")
        src.mkdir()
        dst.mkdir()
        (src / "leaf").write_bytes(b"child")
        (src / "link").symlink_to("leaf")
        os.setxattr(src, KEY, VALUE)
        os.setxattr(src, ACCESS, acl(12345, 7))
        if with_default:
            os.setxattr(src, DEFAULT, acl(12345, 7))
        os.setxattr(dst, DEFAULT, acl(12346, 7))
        copy(command, tmp, "-aT")
        assert (dst / "link").is_symlink()
        return snapshot(dst), snapshot(dst / "leaf")


for with_default in (True, False):
    expected_dir, expected_leaf = tree_case(["cp"], with_default)
    actual_dir, actual_leaf = tree_case(LOCAL, with_default)
    compare_copy(("dir", with_default), expected_dir, actual_dir, None if with_default else DEFAULT)
    compare_copy(("leaf", with_default), expected_leaf, actual_leaf, ACCESS)


# Changing both names at the prompt must not redirect either metadata operation.
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    for name in ("src", "dst"):
        path = root / name
        path.mkdir()
        (path / "leaf").write_bytes(name.encode())
    for path in (root / "src", root / "src/leaf"):
        os.setxattr(path, KEY, VALUE)
        os.setxattr(path, ACCESS, acl(12345, 7 if path.is_dir() else 6))
    with subprocess.Popen([*LOCAL, "-aiT", "src", "dst"], cwd=tmp,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        try:
            assert select.select([proc.stderr], [], [], 5)[0]
            assert b"overwrite" in os.read(proc.stderr.fileno(), 4096)
            for name in ("src", "dst"):
                (root / name).rename(root / (name + "-old"))
                (root / name).mkdir()
                (root / name / "leaf").write_bytes(b"untouched")
            before = snapshot(root / "dst"), snapshot(root / "dst/leaf")
            out, err = proc.communicate(b"y\n", timeout=5)
            assert (proc.returncode, out, err) == (0, b"", b""), (proc.returncode, out, err)
        finally:
            if proc.poll() is None:
                proc.kill()
    for child in ("", "leaf"):
        assert snapshot(root / "src-old" / child) == snapshot(root / "dst-old" / child)
    assert (root / "dst-old/leaf").read_bytes() == b"src"
    assert (root / "dst/leaf").read_bytes() == b"untouched"
    assert before == (snapshot(root / "dst"), snapshot(root / "dst/leaf"))


# A requested user xattr must not silently disappear on an unwritable target.
with tempfile.TemporaryDirectory() as tmp:
    src, dst = Path(tmp, "src"), Path(tmp, "dst")
    src.mkdir()
    dst.mkdir()
    dst.chmod(0o555)
    os.setxattr(src, KEY, VALUE)
    if not os.access(dst, os.W_OK):
        for extra in ([], ["-a"], ["--preserve=all"]):
            result = subprocess.run([*LOCAL, "-RT", "--preserve=xattr", *extra, src, dst],
                                    capture_output=True, timeout=5)
            assert result.returncode == 1 and result.stderr and not result.stdout, result
            assert stat.S_IMODE(dst.stat().st_mode) == 0o555


# Ordinary recursion must not keep descriptors open for every ancestor.
def limit_descriptors():
    resource.setrlimit(resource.RLIMIT_NOFILE, (32, 32))


with tempfile.TemporaryDirectory() as tmp:
    nested = Path(*(["d"] * 36))
    parent = Path(tmp, "src") / nested
    parent.mkdir(parents=True)
    (parent / "leaf").write_bytes(b"deep")
    result = subprocess.run([*LOCAL, "-R", "src", "dst"], cwd=tmp, capture_output=True,
                            preexec_fn=limit_descriptors, timeout=5)
    assert result.returncode == 0 and not result.stderr, result
    assert (Path(tmp, "dst") / nested / "leaf").read_bytes() == b"deep"
