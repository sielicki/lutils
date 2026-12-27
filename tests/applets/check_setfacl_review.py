# SPDX-License-Identifier: Apache-2.0
"""Check partial access ACL edits, including entries hidden by the mask."""

import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile


def run(*args, status=0):
    result = subprocess.run(
        [sys.argv[1], "setfacl", *args], capture_output=True, timeout=5
    )
    assert result.returncode == status, (args, result)
    assert not result.stdout and bool(result.stderr) == bool(status), result


def acl(path):
    return os.getxattr(path, "system.posix_acl_access")


with tempfile.TemporaryDirectory() as tmp:
    first, second, reference = (Path(tmp, name) for name in ("one", "two", "ref"))
    for path in first, second, reference:
        path.touch()
        path.chmod(0o640)

    run("-m", "u::rwx,g::---,o::---", first)
    assert stat.S_IMODE(first.stat().st_mode) == 0o700
    assert "system.posix_acl_access" not in os.listxattr(first)

    run("-m", "u:12345:r--", first, second)
    assert stat.S_IMODE(first.stat().st_mode) == 0o740
    run("--modify=g:12345:--x,u:12346:-w-,m::r--", second)
    assert stat.S_IMODE(second.stat().st_mode) == 0o640

    # Compare every entry, including the user and group sharing an ID.
    system = shutil.which("setfacl")
    if system:
        subprocess.run([system, "-m", "u:12345:r--,g:12345:--x,u:12346:-w-,m::r--",
                        reference], check=True, timeout=5)
    else:
        run("--set=u::rw-,u:12345:r--,u:12346:-w-,g::r--,g:12345:--x,m::r--,o::---",
            reference)
    assert acl(second) == acl(reference)

    run("--modify", "user:12346:r--", second)
    run("--set=u::rw-,u:12345:r--,u:12346:r--,g::r--,g:12345:--x,m::r-x,o::---",
        reference)
    assert acl(second) == acl(reference)
    assert stat.S_IMODE(second.stat().st_mode) == 0o650

    for bad in ("", "o::rwx,bad", "d:u::rwx"):
        run("-m", bad, second, status=1)
        assert acl(second) == acl(reference)
