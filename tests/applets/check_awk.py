# SPDX-License-Identifier: Apache-2.0
"""Reject unsupported syntax before consuming records or writing output."""
import subprocess
import sys


for args in (["{printNR}"], ["{print $-1}"], ["{print $1,}"], ["{print $2"], ["{print $1} {print}"],
             ["-F", "::", "{print}"], ["{print $0 > file}"], ["{system(\"date\")}"]):
    result = subprocess.run([sys.argv[1], "awk", *args], input=b"one two\n",
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr and not result.stdout, result
