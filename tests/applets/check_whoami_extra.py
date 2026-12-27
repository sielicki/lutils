# SPDX-License-Identifier: Apache-2.0
"""Compare whoami option termination and operand errors with GNU whoami."""

import subprocess
import sys


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


for args in [
    ("--",),
    ("first", "second"),
    ("-",),
    ("-x",),
    ("--unknown",),
    ("--", "--help"),
    ("--", "--version"),
    ("--", "--"),
]:
    expected = run("whoami", *args)
    actual = run(sys.argv[1], "whoami", *args)
    assert actual == expected, (args, actual, expected)
