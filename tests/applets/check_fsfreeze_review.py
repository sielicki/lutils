# SPDX-License-Identifier: Apache-2.0
"""Compare fsfreeze errors with util-linux using only nonexistent operands."""
import subprocess
import sys
import tempfile


def run(command, args):
    with tempfile.TemporaryDirectory() as tmp:
        result = subprocess.run([*command, *args], cwd=tmp, capture_output=True, timeout=5)
    assert result.returncode == 1 and not result.stdout, (args, result)
    return result.stderr


for args in (
    ("--freeze", "missing-path"),
    ("--unfreeze", "missing parent/child"),
    ("-f", "--", "--unfreeze"),
    ("--unfreeze", "--", "-f"),
    ("missing", "-u"),
    ("-f", "--unfreeze"),
    ("-u", "--freeze", "missing"),
    ("-f", "-u", "--unknown"),
    ("-f", "--"),
    ("-u", "missing", "--", "another"),
    ("--", "-u"),
):
    expected = run(["fsfreeze"], args)
    actual = run([sys.argv[1], "fsfreeze"], args)
    assert actual == expected, (args, expected, actual)
