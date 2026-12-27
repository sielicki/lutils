# SPDX-License-Identifier: Apache-2.0
"""Compare the extended CPU column with util-linux on this Linux host."""
import subprocess
import sys


expected = subprocess.run(["lscpu", "--extended=CPU"], capture_output=True,
                          check=True, timeout=15).stdout
for option in ("--extended=CPU", "-e=CPU"):
    result = subprocess.run([sys.argv[1], "lscpu", option], capture_output=True,
                            timeout=15)
    assert result.returncode == 0 and not result.stderr, result
    assert result.stdout == expected, (option, result.stdout, expected)

bad = subprocess.run([sys.argv[1], "lscpu", "--extended=INVALID"],
                     capture_output=True, timeout=15)
assert bad.returncode == 1 and bad.stderr and not bad.stdout, bad
