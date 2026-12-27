# SPDX-License-Identifier: Apache-2.0
"""Check timestamp suppression using a saved log only."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, code=0):
    result = subprocess.run(
        [sys.argv[1], "dmesg", *args], capture_output=True, timeout=10
    )
    assert result.returncode == code, (args, result.returncode, result.stderr)
    if code == 0:
        assert not result.stderr, result.stderr
    return result.stdout


with tempfile.TemporaryDirectory() as directory:
    log = Path(directory) / "messages"
    log.write_bytes(
        b"<6>[    0.000012] boot [ok]\n"
        b"<3>[10]  indented\n"
        b"[2.5]no space\n"
        b"<4>[driver] reported [3.000000]\n"
        b"<4>[1.2.3] malformed\n"
        b"[12.3 no closing bracket"
    )
    expected = (
        b"boot [ok]\n indented\nno space\n[driver] reported [3.000000]\n"
        b"[1.2.3] malformed\n[12.3 no closing bracket"
    )
    assert run("-t", "-F", log) == expected
    assert run("--file", log, "--notime") == expected
    assert run("--raw", "--notime", "-F", log, code=1) == b""
