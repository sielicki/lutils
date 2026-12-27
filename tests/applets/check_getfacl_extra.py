# SPDX-License-Identifier: Apache-2.0
"""Check access ACL options, displayed paths and per-file separators."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, status=0):
    p = subprocess.run(
        [sys.argv[1], "getfacl", *args], cwd=tmp, capture_output=True,
        text=True, timeout=5,
    )
    assert p.returncode == status, (args, p)
    return p.stdout, p.stderr


with tempfile.TemporaryDirectory() as tmp:
    first = Path(tmp, "input")
    second = Path(tmp, "-p")
    first.touch()
    first.chmod(0o640)
    second.touch()
    second.chmod(0o600)
    acl = "user::rw-\ngroup::r--\nother::---\n\n"
    other_acl = "user::rw-\ngroup::---\nother::---\n\n"

    for flags in (("-acp",), ("-p", "-c", "-a"),
                  ("--access", "--omit-header", "--absolute-names")):
        assert run(*flags, first, "--", second.name) == (acl + other_acl, "")

    for flag in ("-p", "--absolute-names"):
        out, err = run(flag, first)
        assert not err and out.startswith(f"# file: {first}\n") and out.endswith(acl)

    out, err = run("--access", first, second)
    assert out.startswith(f"# file: {str(first).lstrip('/')}\n")
    assert err == "getfacl: Removing leading '/' from absolute path names\n"
    assert run("./input", "-c") == (acl, "")
    assert run("-acx", first, status=1)[0] == ""
    assert run("--access", status=1)[0] == ""
