# SPDX-License-Identifier: Apache-2.0
"""Reject invalid intervals before sleeping or wrapping a UInt32."""
import subprocess
import sys


for args in [[], ["-1"], ["0.001"], ["4294967296"], ["0", "1"]]:
    p = subprocess.run([sys.argv[1], "usleep", *args], capture_output=True, timeout=5)
    assert p.returncode == 1 and not p.stdout and p.stderr, p
