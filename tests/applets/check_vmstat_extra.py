# SPDX-License-Identifier: Apache-2.0
"""Check vmstat's one-shot fork count against the live Linux counter."""

from pathlib import Path
import subprocess
import sys


def forks():
    lines = Path("/proc/stat").read_text().splitlines()
    return int(next(line for line in lines if line.startswith("processes ")).split()[1])


for option in ("-f", "--forks"):
    before = forks()
    result = subprocess.run(
        [sys.argv[1], "vmstat", option], capture_output=True, text=True, timeout=15
    )
    after = forks()
    assert result.returncode == 0 and not result.stderr, (option, result)
    count = int(result.stdout.split()[0])
    assert before <= count <= after, (option, before, count, after)
    assert result.stdout == f"{count:13d} forks\n", (option, result.stdout)
