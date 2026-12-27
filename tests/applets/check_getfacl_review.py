# SPDX-License-Identifier: Apache-2.0
"""Check default getfacl headers and special permission flags."""

import grp
from pathlib import Path
import pwd
import shutil
import subprocess
import sys
import tempfile


def check(args, expected):
    commands = [[sys.argv[1], "getfacl"]]
    if reference := shutil.which("getfacl"):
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
