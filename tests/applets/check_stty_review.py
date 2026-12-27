# SPDX-License-Identifier: Apache-2.0
"""Compare stty diagnostics on a pipe with GNU stty."""
import subprocess
import sys


def run(command, args):
    result = subprocess.run(
        [*command, *args], input=b"", capture_output=True, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


for args in ([], ["-a"], ["--all"], ["size"], ["echo"], ["-echo"], ["icanon"], ["-icanon"]):
    expected = run(["stty"], args)
    actual = run([sys.argv[1], "stty"], args)
    assert expected[0] == 1 and actual == expected, (args, actual, expected)
