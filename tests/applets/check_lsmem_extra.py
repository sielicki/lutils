# SPDX-License-Identifier: Apache-2.0
"""Check lsmem heading suppression against the same host's memory blocks."""

import subprocess
import sys


def run(*args, code=0):
    result = subprocess.run(
        [sys.argv[1], "lsmem", *args], capture_output=True, text=True, timeout=15
    )
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout


header, _, rows = run().partition("\n")
assert header == "RANGE STATE BLOCK" and rows
assert run("-n") == rows
assert run("--noheadings") == rows

heading, _, ranges = run("-o", "RANGE").partition("\n")
assert heading == "RANGE" and ranges
assert run("-n", "-o", "RANGE") == ranges
assert run("--output", "RANGE", "--noheadings") == ranges
assert run("-o", "-n", "RANGE", code=1) == ""
