# SPDX-License-Identifier: Apache-2.0
"""Compare pidwait's no-match warning at the Linux comm size boundary."""
import secrets
import subprocess
import sys


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


name = "p" + secrets.token_hex(7)  # 15 bytes, unlikely to name a real process
for args in (
    (name,),
    (name + "x",),
    ("-x", name[:-1] + "é"),
    ("--exact", name + "[ab]"),
    (name + "x|" + name + "y",),
):
    expected = run("pidwait", *args)
    assert expected[:2] == (1, b""), (args, expected)
    actual = run(sys.argv[1], "pidwait", *args)
    assert actual == expected, (args, expected, actual)
