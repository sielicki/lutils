# SPDX-License-Identifier: Apache-2.0
"""Check short ACL listings and per-file failures against Linux chacl."""

import os
from pathlib import Path
import pwd
import shutil
import subprocess
import sys
import tempfile


def check(paths, stdout, stderr="", status=0):
    commands = [[sys.argv[1], "chacl"]]
    if reference := shutil.which("chacl", path=os.environ.get("LUTILS_ACL_BIN")):
        commands.append([reference])
    for command in commands:
        result = subprocess.run(
            [*command, "-l", *paths], cwd=tmp, text=True, capture_output=True, timeout=5,
        )
        assert (result.returncode, result.stdout, result.stderr) == (status, stdout, stderr), result


with tempfile.TemporaryDirectory() as tmp:
    file = Path(tmp, "input")
    file.touch()
    file.chmod(0o640)
    line = "input [u::rw-,g::r--,o::---]\n"
    check(["input"], line)
    check(["missing", "input", "input/child"], line,
          "chacl: cannot get access ACL on 'missing': No such file or directory\n"
          "chacl: cannot get access ACL on 'input/child': Not a directory\n", 2)

    # Hidden permissions must not add effective-permission comments.
    subprocess.run([sys.argv[1], "chacl", "u::rw-,u:0:rwx,g::r-x,m::r--,o::---", file],
                   check=True, timeout=5)
    extended = f"u::rw-,u:{pwd.getpwuid(0).pw_name}:rwx,g::r-x,m::r--,o::---"
    folder = Path(tmp, "-folder")
    folder.mkdir()
    folder.chmod(0o750)
    os.setxattr(folder, "system.posix_acl_default", os.getxattr(file, "system.posix_acl_access"))
    check(["--", "input", "-folder"],
          f"input [{extended}]\n-folder [u::rwx,g::r-x,o::---/{extended}]\n")
