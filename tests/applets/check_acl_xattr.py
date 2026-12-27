# SPDX-License-Identifier: Apache-2.0
"""Check ACL tools against the Linux xattr wire format independently of libacl."""

import grp
import os
from pathlib import Path
import pwd
import struct
import subprocess
import sys
import tempfile


def run(*args, status=0):
    result = subprocess.run([sys.argv[1], *args], capture_output=True, timeout=5)
    assert result.returncode == status, (args, result)
    assert bool(result.stderr) == bool(status), result
    return result.stdout


def raw(*entries):
    return struct.pack("<I", 2) + b"".join(struct.pack("<HHI", *entry) for entry in entries)


access = "system.posix_acl_access"
default = "system.posix_acl_default"
undefined = 0xFFFFFFFF
user = pwd.getpwuid(0).pw_name
group = grp.getgrgid(0).gr_name

with tempfile.TemporaryDirectory() as tmp:
    file = Path(tmp, "target")
    file.touch(mode=0o600)
    alias = Path(tmp, "alias")
    alias.symlink_to(file)
    uid = 0x01020304
    run("setfacl", "--set", f"o::---,m::r--,g:{group}:w,u:{uid}:x,g::rx,u:{user}:rw,u::rw", alias)
    before = raw((1, 6, undefined), (2, 6, 0), (2, 1, uid), (4, 5, undefined),
                 (8, 2, 0), (16, 4, undefined), (32, 0, undefined))
    assert os.getxattr(file, access) == before

    # Malformed replacements leave the entire extended ACL untouched.
    for bad in ("u::r,g::w,o::x,o::r", "u::r,u:1:x,g::r,o::r",
                "u::r,g::r,m::r,u:4294967295:x,o::r", "u::rw,g::r,m:0:r,o::r"):
        assert not run("setfacl", "--set", bad, file, status=1)
        assert os.getxattr(file, access) == before

    run("setfacl", "-m", f"g:{group}:r", alias)
    assert os.getxattr(file, access) == raw(
        (1, 6, undefined), (2, 6, 0), (2, 1, uid), (4, 5, undefined),
        (8, 4, 0), (16, 7, undefined), (32, 0, undefined))
    run("chacl", "-R", alias)
    assert access not in os.listxattr(file)
    assert file.stat().st_mode & 0o777 == 0o650

    # Read independently installed bytes in both long and abbreviated forms.
    folder = Path(tmp, "dir")
    folder.mkdir()
    folder.chmod(0o750)
    masked = raw((1, 6, undefined), (2, 7, 0), (4, 4, undefined),
                 (16, 4, undefined), (32, 0, undefined))
    os.setxattr(file, access, masked)
    os.setxattr(folder, default, masked)
    long = run("getfacl", "-cp", alias)
    assert long == f"user::rw-\nuser:{user}:rwx\t#effective:r--\ngroup::r--\nmask::r--\nother::---\n\n".encode(), long
    short = f"u::rw-,u:{user}:rwx,g::r--,m::r--,o::---"
    assert run("chacl", "-l", folder) == f"{folder} [u::rwx,g::r-x,o::---/{short}]\n".encode()
