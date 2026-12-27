# SPDX-License-Identifier: Apache-2.0
"""Check scientific formats and default decimal precision against GNU seq."""

import subprocess
import sys


for args in (
    ("1", "0.1", "1.2"),
    ("-f", "%e", "-1", "0.5", "1"),
    ("-f", "%.0E", "8.5", "1", "10.5"),
    ("-f", "%.2e", "998", "0.5", "1001"),  # 999.5 rounds up to 1.00e+03.
    ("-f", "[%+013.3E]", "-0.001953125", "0.0009765625", "0.001953125"),
    ("-f", "%-11.1e%%", "1e-100", "1e-100"),
):
    expected = subprocess.run(["seq", *args], capture_output=True, timeout=5, check=True)
    actual = subprocess.run(
        [sys.argv[1], "seq", *args], capture_output=True, timeout=5, check=True
    )
    if (actual.stdout, actual.stderr) != (expected.stdout, expected.stderr):
        raise AssertionError(f"{args!r}: expected {expected!r}, got {actual!r}")
