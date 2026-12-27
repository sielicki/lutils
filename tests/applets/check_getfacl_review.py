# SPDX-License-Identifier: Apache-2.0
"""Check getfacl headers, special permission flags and directory defaults."""

import grp
import os
from pathlib import Path
import pwd
import shutil
import struct
import subprocess
import sys
import tempfile


def check(args, expected):
    commands = [[sys.argv[1], "getfacl"]]
    if reference := shutil.which("getfacl", path=os.environ.get("LUTILS_ACL_BIN")):
        commands.append([reference])
    for command in commands:
        result = subprocess.run(
            [*command, *args], cwd=tmp, text=True, capture_output=True, timeout=5,
        )
        assert (result.returncode, result.stdout, result.stderr) == (0, expected, ""), result


def header(path):
    info = path.stat()
    owner = pwd.getpwuid(info.st_uid).pw_name
    group = grp.getgrgid(info.st_gid).gr_name
    return f"# file: {path.name}\n# owner: {owner}\n# group: {group}\n"


with tempfile.TemporaryDirectory() as tmp:
    first = Path(tmp, "input")
    first.touch()
    first.chmod(0o640)
    folder = Path(tmp, "folder")
    folder.mkdir()
    folder.chmod(0o1750)
    alias = Path(tmp, "alias")
    alias.symlink_to(folder.name)

    acl = "user::rw-\ngroup::r--\nother::---\n\n"
    folder_acl = "user::rwx\ngroup::r-x\nother::---\n\n"
    check(["input"], header(first) + acl)
    check(["-a", "input", "alias"],
          header(first) + acl + header(alias) + "# flags: --t\n" + folder_acl)
    check(["-c", "alias"], folder_acl)

    # Install a masked ACL containing resolvable UID and GID qualifiers.
    undef = 0xFFFFFFFF
    entries = [(1, 7, undef), (2, 7, 0), (4, 4, undef), (8, 6, 0), (16, 4, undef), (32, 0, undef)]
    data = struct.pack("<I", 2) + b"".join(struct.pack("<HHI", *e) for e in entries)
    os.setxattr(first, "system.posix_acl_access", data)
    os.setxattr(folder, "system.posix_acl_default", data)
    lines = ["user::rwx", "user:0:rwx\t#effective:r--", "group::r--",
             "group:0:rw-\t#effective:r--", "mask::r--", "other::---"]
    numeric = "\n".join(lines) + "\n\n"
    combined = folder_acl[:-1] + "".join(f"default:{line}\n" for line in lines) + "\n"
    check(["-can", "input", "alias"], numeric + folder_acl)
    check(["-c", "--numeric", "--default", "input", "alias"], numeric)
    check(["-cn", "folder"], combined)
    check(["-cdan", "alias"], combined)
