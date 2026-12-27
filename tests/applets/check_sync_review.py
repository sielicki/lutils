# SPDX-License-Identifier: Apache-2.0
"""Compare file-specific sync failures with GNU sync on private fixtures."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(cwd, locale, command, args):
    result = subprocess.run(
        [*command, *args], cwd=cwd, env={**os.environ, "LC_ALL": locale},
        capture_output=True, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as tmp:
    data = Path(tmp, "data")
    data.write_bytes(b"unchanged")
    os.mkfifo(Path(tmp, "pipe"))
    for locale in ("C", "C.UTF-8"):
        for args in (
            ["missing-file"],
            ["missing one", "data", "pipe", "data/child", "last"],
            ["--data", "café.txt", "can't", "new\nline", "--", "-d"],
        ):
            expected = run(tmp, locale, ["sync"], args)
            actual = run(tmp, locale, [sys.argv[1], "sync"], args)
            assert expected[0] == 1 and actual == expected, (locale, args, expected, actual)
            assert data.read_bytes() == b"unchanged"
            assert set(os.listdir(tmp)) == {"data", "pipe"}
