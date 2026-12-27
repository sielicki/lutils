# SPDX-License-Identifier: Apache-2.0
"""Malformed expressions stop before any subsequent statement executes."""
import subprocess
import sys


for expr in ("2+", "1 2", "(3*4", "1/0", "8%0", "x=3)", "3.5", "2^100001", "(" * 500 + "1"):
    result = subprocess.run([sys.argv[1], "bc"], input=f"{expr}; 42\n".encode(),
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr and not result.stdout, result


for expr in ("1/(1-1)", "scale=-1", "scale=10001", "s(1)"):
    result = subprocess.run([sys.argv[1], "bc", "-l"], input=f"3/2; {expr}; 42\n".encode(),
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr, result
    assert result.stdout == b"1.50000000000000000000\n", result
