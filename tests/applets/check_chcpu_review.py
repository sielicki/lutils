# SPDX-License-Identifier: Apache-2.0
"""Reject malformed enable requests before reading the CPU inventory."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=10)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as root:
    command = [sys.argv[1], "chcpu", "--sysroot", root]
    # Only pass nonnumeric operands to the host tool. The empty sysroot
    # makes any premature attempt to read online or present fail.
    for flag, value in (("--enable", "invalid-cpu"), ("-e", "bogus")):
        expected = run("chcpu", flag, value)
        assert expected[0] == 1 and not expected[1] and expected[2], expected
        actual = run(*command, flag, value)
        assert actual == expected, (actual, expected)

    base = Path(root) / "sys/devices/system/cpu"
    (base / "cpu1").mkdir(parents=True)
    (base / "online").write_text("0\n")
    (base / "present").write_text("0-1\n")
    control = base / "cpu1/online"
    control.write_text("0\n")
    assert run(*command, "--enable=1,bad") == (
        1, b"", b"chcpu: failed to parse CPU list: 1,bad\n"
    )
    assert control.read_text() == "0\n"
