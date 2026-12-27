# SPDX-License-Identifier: Apache-2.0
"""Compare who option handling with GNU who using private login records."""

from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run(args, cwd=work, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


def compare(*args, status):
    expected = run("who", *args)
    actual = run(sys.argv[1], "who", *args)
    assert expected[0] == status and actual == expected, (args, actual, expected)


with tempfile.TemporaryDirectory() as work:
    # Linux x86-64 utmpx USER_PROCESS entry.
    record = struct.pack("<h6x32s4x32s308x", 7, b"tty1", b"alice")
    for name in ("-", "-q", "--count", "--help", "-qx", "--invalid-option"):
        Path(work, name).write_bytes(record)
        compare("-q", "--", name, status=0)

    compare("-", "-qq", status=0)
    for option in ("--invalid-option", "-x", "-qx", "--count=1"):
        compare(option, status=1)
