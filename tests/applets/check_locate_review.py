# SPDX-License-Identifier: Apache-2.0
"""Check database selection and errors for locate's private NUL index."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


env = {**os.environ, "LC_ALL": "C"}
env.pop("LOCATE_PATH", None)


def run(command, *args):
    result = subprocess.run(
        [*command, *args], cwd=work, capture_output=True, timeout=10, env=env,
    )
    return result.returncode, result.stdout, result.stderr


locate = [sys.argv[1], "locate"]
reference = shutil.which("plocate")
with tempfile.TemporaryDirectory() as work:
    path = "absent index.db"
    for args in (("-d", path, "hit"), (f"--database={path}", "hit")):
        actual = run(locate, *args)
        assert actual == (1, b"", f"{path}: No such file or directory\n".encode()), actual
        if reference:
            assert actual == run([reference], *args)
    assert not list(Path(work).iterdir())

    db = Path(work) / "my paths"
    db.write_bytes(b"/a/hit\0/b/--help\0/c/hit\nfile\0")
    assert run(locate, "--database", db, "hit") == (0, b"/a/hit\n/c/hit\nfile\n", b"")
    for args in (("-0", f"--database={db}"), (f"-d{db}", "--null")):
        assert run(locate, *args, "hit") == (0, b"/a/hit\0/c/hit\nfile\0", b"")
    assert run(locate, "-d", db, "--", "--help") == (0, b"/b/--help\n", b"")
    assert run(locate, "--database", db, "absent") == (1, b"", b"")
    for args in (("--database=", "hit"), ("--database", db, "-0"), ("-d", db, "-d", db, "hit")):
        status, output, error = run(locate, *args)
        assert status == 1 and not output and error.startswith(b"locate: expected"), args
