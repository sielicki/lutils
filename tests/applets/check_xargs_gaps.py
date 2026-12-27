# SPDX-License-Identifier: Apache-2.0
"""Reject embedded NULs, invalid options and missing files before launching children."""

import subprocess
import sys
import tempfile
from pathlib import Path


def run(data, *args, cwd=None):
    result = subprocess.run(
        [sys.argv[1], "xargs", *args], input=data, cwd=cwd, capture_output=True, timeout=5
    )
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as directory:
    child = [sys.executable, "-c", "open('ran', 'w').close()", "{}"]
    for options, data in [
        ([], b"name\0suffix\n"),
        (["-n", "1"], b"first 'bad\0argument'\n"),
        (["-I", "{}"], b"first\nbad\0argument\n"),
        (["-0", "-d", ",", "-n", "1"], b"first,bad\0argument,"),
    ]:
        status, out, err = run(data, *options, *child, cwd=directory)
        assert not (Path(directory) / "ran").exists(), options
        assert status == 1 and not out and b"NUL" in err and b"-0" in err, (options, status, out, err)

    for options in (["-a", "missing"], ["-s1"], ["-L0"], ["--max-chars=0"]):
        status, out, err = run(b"item\n", *options, *child, cwd=directory)
        assert status == 1 and not out and err, (options, status, out, err)
        assert not (Path(directory) / "ran").exists(), options


for options in [["-0"], ["-d", r"\0"]]:
    data = b"first item\0second\0"
    expected = (0, b"[first item][second]", b"")
    assert run(data, *options, "printf", "[%s]") == expected
    assert run(data, *options, "-I", "{}", "printf", "[%s]", "{}") == expected
