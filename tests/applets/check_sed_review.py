# SPDX-License-Identifier: Apache-2.0
"""Check literal substitution printing against GNU sed."""

import subprocess
import sys


def check(data, *args):
    def run(*command):
        result = subprocess.run(
            [*command, *args], input=data, capture_output=True, timeout=10
        )
        return result.returncode, result.stdout, result.stderr

    expected = run("sed")
    actual = run(sys.argv[1], "sed")
    if expected[0] != 0 or actual != expected:
        raise AssertionError(f"{args}: expected {expected!r}, got {actual!r}")


check(b"miss\nold old\nold", "-n", "s/old/new/p")
check(b"old\nmiss\n", "s/old/new/p")
check(b"x\nmiss\nx\n", "-n", "s/x/&/p")
check(b"x\nxx\nxxx\nx\n", "-n", "2,3s/x/[&]/gp")
check(b"xx\nmiss\n", "-n", "s/x//pg")
check(b"aa\nb\n", "-n", "-e", "s/a/b/p", "-e", "s/b/c/p", "-e", "d")
