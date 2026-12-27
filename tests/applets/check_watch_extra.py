# SPDX-License-Identifier: Apache-2.0
"""Check noninteractive watch error handling and repetition."""
import subprocess
import sys


def check(*options, status, runs):
    result = subprocess.run(
        [sys.argv[1], "watch", "-t", "-n", "0.1", "--count", "2", *options,
         "sh", "-c", f"echo tick; exit {status}"],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10,
    )
    assert result.returncode == status, result
    assert result.stdout == "tick\n" * runs, result
    assert result.stderr == "", result


for flag in ("-e", "--errexit"):
    check(flag, status=7, runs=1)
    check(flag, status=0, runs=2)

check(status=7, runs=2)
