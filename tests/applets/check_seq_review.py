# SPDX-License-Identifier: Apache-2.0
"""Compare seq's significant digits and halfway rounding with GNU seq."""

import subprocess
import sys


for args in (
    ("%g", "1.00", "0.25", "2.000"),
    ("%g", "1234567", "1234567"),
    ("%.3g", "998", "0.5", "1001"),  # Rounding 999.5 changes notation.
    ("%.2g", "0.00001", "0.00001", "0.0001"),
    ("[%+011.2G]", "-250", "50", "250"),
    ("%.0g", "-3.5", "1", "3.5"),
    ("%.1f", "-1.25", "0.5", "1.25"),
):
    reference = subprocess.run(
        ["seq", "-f", *args], capture_output=True, timeout=5, check=True
    )
    actual = subprocess.run(
        [sys.argv[1], "seq", "-f", *args], capture_output=True, timeout=5, check=True
    )
    if (actual.stdout, actual.stderr) != (reference.stdout, reference.stderr):
        raise AssertionError(f"{args!r}: expected {reference!r}, got {actual!r}")
