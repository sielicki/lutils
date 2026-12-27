# SPDX-License-Identifier: Apache-2.0
"""A printable run can start before the next read and qualify on the next one."""
import subprocess
import sys


boundary = 4 * 1024 * 1024
result = subprocess.run([sys.argv[1], "strings", "-t", "d"],
                        input=b"\0" * (boundary - 2) + b"abcd\0xyz",
                        capture_output=True, timeout=10)
assert (result.returncode, result.stdout, result.stderr) == (
    0, f"{boundary - 2:7d} abcd\n".encode(), b""), result
