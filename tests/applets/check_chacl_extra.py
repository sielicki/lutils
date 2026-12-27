# SPDX-License-Identifier: Apache-2.0
"""Check that chacl -R keeps the three base entries on each operand."""
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile


def chacl(*args, status=0):
    result = subprocess.run(
        [sys.argv[1], "chacl", *args], capture_output=True, timeout=5
    )
    assert result.returncode == status, (args, result.returncode, result.stderr)
    assert not result.stdout
    assert bool(result.stderr) == bool(status), result.stderr


with tempfile.TemporaryDirectory() as tmp:
    file = Path(tmp, "file")
    file.touch()
    directory = Path(tmp, "directory")
    directory.mkdir()
    paths = (file, directory)

    # The mask hides the owning group's execute permission until it is removed.
    chacl("u::rwx,u:0:r--,g::r-x,g:0:r--,m::r--,o::---", *paths)
    for path in paths:
        assert stat.S_IMODE(path.stat().st_mode) == 0o740
        assert "system.posix_acl_access" in os.listxattr(path)

    chacl("-R", *paths)
    for path in paths:
        assert stat.S_IMODE(path.stat().st_mode) == 0o750
        assert "system.posix_acl_access" not in os.listxattr(path)
    chacl("-R", file)  # An already minimal ACL is valid.
    chacl("-R", status=1)
    chacl("-R", Path(tmp, "missing"), status=1)
