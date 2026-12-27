# SPDX-License-Identifier: Apache-2.0
"""Check snapshot scaling against each row's own live load average."""
from decimal import Decimal
import subprocess
import sys


def run(*args, code=0):
    result = subprocess.run([sys.argv[1], "tload", *args], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == code, (args, result)
    if code:
        assert result.stderr and not result.stdout, (args, result)
    return result.stdout


for args, scale in [
    ([], "1"),
    (["-s", "3"], "3"),
    (["--scale", "0.5"], "0.5"),
    (["-s2.5"], "2.5"),
    (["--scale=10000"], "10000"),
    (["-s8", "--scale=0"], "1"),
]:
    rows = run(*args).splitlines()
    assert len(rows) == 3, rows
    for label, row in zip(("1m", "5m", "15m"), rows):
        period, average, bar = row.split(" ")
        assert period == label, row
        width = min(70, int(Decimal(average) * Decimal(scale)))
        assert bar == "#" * width, (args, row, width)

for args in (["-s"], ["--scale="], ["-s", "-1"], ["--scale", "bad"], ["-s2", "tty"]):
    run(*args, code=1)
