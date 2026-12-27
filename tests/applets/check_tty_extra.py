# SPDX-License-Identifier: Apache-2.0
"""Compare tty option handling with GNU tty on both kinds of stdin."""

import os
import subprocess
import sys


def check(stdin, *args):
    def run(*command):
        result = subprocess.run(
            [*command, *args], stdin=stdin, capture_output=True, timeout=5
        )
        # Usage diagnostics differ in wording.
        return result.returncode, result.stdout, bool(result.stderr)

    expected = run("tty")
    actual = run(sys.argv[1], "tty")
    assert actual == expected, (args, actual, expected)


master, slave = os.openpty()
try:
    for stdin in (subprocess.DEVNULL, slave):
        check(stdin, "--")
        check(stdin, "-s", "-s")
        check(stdin, "-sss")
        check(stdin, "--quiet", "-s", "--silent", "--")
        check(stdin, "--", "-s")
        check(stdin, "-sx")
finally:
    os.close(slave)
    os.close(master)
