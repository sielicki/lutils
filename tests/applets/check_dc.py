# SPDX-License-Identifier: Apache-2.0
"""Arithmetic errors terminate the script before subsequent output."""
import subprocess
import sys


for expr in ("1 +", "1 0 /", "5 0 ~", "4 _1 ^"):
    result = subprocess.run([sys.argv[1], "dc", "-e", expr + " 99 p"],
                            capture_output=True, timeout=10)
    assert result.returncode == 1 and result.stderr and not result.stdout, result
