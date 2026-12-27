# SPDX-License-Identifier: Apache-2.0
"""Exercise complete ACL replacement from files and stdin on private fixtures."""

from pathlib import Path
import stat
import subprocess
import sys
import tempfile


def run(*args, data=b"", status=0):
    result = subprocess.run(
        [sys.argv[1], "setfacl", *args], input=data, capture_output=True, timeout=5
    )
    assert result.returncode == status, (args, result.returncode, result.stderr)
    assert result.stdout == b""
    assert bool(result.stderr) == bool(status), result.stderr


with tempfile.TemporaryDirectory() as tmp:
    first, second = Path(tmp, "first"), Path(tmp, "second")
    for target in (first, second):
        target.touch(mode=0o600)
    source = Path(tmp, "acl")
    source.write_text("# file: original\nuser::rwx\ngroup::r--  # note\nother::---\n\n")
    run(f"--set-file={source}", first, second)
    assert stat.S_IMODE(first.stat().st_mode) == stat.S_IMODE(second.stat().st_mode) == 0o740

    run("--set-file", "-", first, data=b"u::rw-\ng::---\no::---")
    assert stat.S_IMODE(first.stat().st_mode) == 0o600

    for invalid in (b"# empty\n", b"user::rwx\n", b"u::rwx\ng::---\no::---\0bad"):
        run("--set-file=-", first, data=invalid, status=1)
        assert stat.S_IMODE(first.stat().st_mode) == 0o600
