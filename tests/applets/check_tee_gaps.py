# SPDX-License-Identifier: Apache-2.0
"""Compare tee's handling of failed writes and flushes with GNU tee."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(command, data, fail_stdout):
    with tempfile.TemporaryDirectory() as work, open("/dev/full", "wb") as full:
        files = ["before", "after"]
        if not fail_stdout:
            files.insert(1, "/dev/full")
        result = subprocess.run(
            [*command, *files], cwd=work, input=data, timeout=5,
            stdout=full if fail_stdout else subprocess.PIPE, stderr=subprocess.PIPE,
        )
        assert result.returncode == 1, (command, result.returncode, result.stderr)
        if not fail_stdout:
            assert result.stdout == data, command
        for name in ("before", "after"):
            assert Path(work, name).read_bytes() == data, (command, name)
        return result.stderr


for payload in (b"small\x00write", bytes(range(256)) * 129 + b"tail"):
    for redirect in (False, True):
        expected = run(["tee"], payload, redirect)
        actual = run([sys.argv[1], "tee"], payload, redirect)
        assert actual == expected, (len(payload), redirect, actual, expected)
