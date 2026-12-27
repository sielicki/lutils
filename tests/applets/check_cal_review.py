# SPDX-License-Identifier: Apache-2.0
"""Check util-linux's fixed 20-column, six-week month layout byte for byte."""

import subprocess
import sys


def check(month, year, title, weeks):
    lines = [title, "Su Mo Tu We Th Fr Sa", *weeks]
    expected = "".join(line.ljust(20) + "\n" for line in lines).encode()
    proc = subprocess.run([sys.argv[1], "cal", month, year], capture_output=True, timeout=10)
    if (proc.returncode, proc.stdout, proc.stderr) != (0, expected, b""):
        raise AssertionError(f"{month} {year}: {proc!r}, expected {expected!r}")


# Four complete weeks leave two blank rows.
check("2", "2015", "    February 2015", [
    " 1  2  3  4  5  6  7",
    " 8  9 10 11 12 13 14",
    "15 16 17 18 19 20 21",
    "22 23 24 25 26 27 28",
    "",
    "",
])

# A partial sixth week still occupies the full width.
january = [
    "                   1",
    " 2  3  4  5  6  7  8",
    " 9 10 11 12 13 14 15",
    "16 17 18 19 20 21 22",
    "23 24 25 26 27 28 29",
    "30 31",
]
check("1", "2000", "    January 2000", january)
check("1", "203", "    January 0203", january)
