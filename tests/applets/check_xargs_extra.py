# SPDX-License-Identifier: Apache-2.0
"""Compare xargs long options with GNU findutils on the Linux runner."""

import subprocess
import sys


def check(data, *args):
    def run(*command):
        result = subprocess.run([*command, *args], input=data, capture_output=True, timeout=5)
        return result.returncode, result.stdout, result.stderr

    expected = run("/usr/bin/xargs")
    actual = run(sys.argv[1], "xargs")
    assert expected[0] == 0 and actual == expected, (args, expected, actual)


check(b"a b\0c\nd\0last", "--null", "--max-args=2", "printf", "%s[%s,%s]\\n", "batch")
check(b"one 'two words' three\n", "--max-args", "2", "echo", "batch")
check(b"  \n", "--no-run-if-empty", "printf", "unexpected")
check(b"item\n", "--no-run-if-empty", "--", "printf", "%s\\n", "--max-args=2")
