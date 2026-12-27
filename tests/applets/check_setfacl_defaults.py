# SPDX-License-Identifier: Apache-2.0
"""Exercise edits on ACLs installed independently as Linux xattr bytes."""

import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def raw(*entries):
    return struct.pack("<I", 2) + b"".join(struct.pack("<HHI", *entry) for entry in entries)


def run(*args, status=0):
    result = subprocess.run([sys.argv[1], "setfacl", *args],
                            capture_output=True, timeout=5)
    assert result.returncode == status and bool(result.stderr) == bool(status), result
    return result.stdout


access = "system.posix_acl_access"
default = "system.posix_acl_default"
none = 0xFFFFFFFF
masked = raw((1, 7, none), (2, 7, 12345), (4, 5, none), (16, 4, none), (32, 0, none))

with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp, "dir")
    folder.mkdir()
    link = Path(tmp, "link")
    link.symlink_to(folder)
    os.setxattr(folder, access, masked)
    os.setxattr(folder, default, masked)

    assert not run("-d", "-b", link, status=1)
    assert os.getxattr(folder, access) == os.getxattr(folder, default) == masked

    file = Path(tmp, "file")
    file.touch()
    os.setxattr(file, access, masked)
    for flags in ([], ["--test"]):
        assert not run(*flags, "-m", "u::rw-,d:g::rwx", file, status=1)
        assert os.getxattr(file, access) == masked
        assert file.stat().st_mode & 0o777 == 0o740

    assert run("--test", "-m", "u::rw-,d:g::rwx", link)
    assert os.getxattr(folder, access) == os.getxattr(folder, default) == masked

    assert not run("-n", "-m", "u:12345:rw-,d:u:12345:rw-", link)
    changed = raw((1, 7, none), (2, 6, 12345), (4, 5, none), (16, 4, none), (32, 0, none))
    assert os.getxattr(folder, access) == os.getxattr(folder, default) == changed

    assert not run("--remove-default", folder)
    assert not run("-k", folder)
    assert default not in os.listxattr(folder)
    assert os.getxattr(folder, access) == changed

    # Missing default base entries copy the owning group, including its masked execute bit.
    assert not run("-m", "d:u::rwx", folder)
    assert os.getxattr(folder, default) == raw((1, 7, none), (4, 5, none), (32, 0, none))

    # Removing the mask must not grant the group execute permission.
    assert not run("--remove-all", link)
    assert not {access, default}.intersection(os.listxattr(folder))
    assert folder.stat().st_mode & 0o777 == 0o740
