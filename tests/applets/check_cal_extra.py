# SPDX-License-Identifier: Apache-2.0
"""Check the week origin and line breaks against Python's Gregorian calendar."""

import calendar
import subprocess
import sys


def check(args, expected):
    proc = subprocess.run([sys.argv[1], "cal", *args], capture_output=True, timeout=10)
    if (proc.returncode, proc.stdout, proc.stderr) != (0, expected.encode(), b""):
        raise AssertionError(f"{args}: {proc!r}")


def month_text(cal, month):
    # Preserve Python's Gregorian weeks in util-linux's fixed-size grid.
    lines = cal.formatmonth(2024, month).splitlines()
    title = lines[0].strip()
    lines[0] = " " * ((21 - len(title)) // 2) + title
    lines.extend([""] * (8 - len(lines)))
    return "".join(line.ljust(20) + "\n" for line in lines)


monday = calendar.TextCalendar(calendar.MONDAY)
# September 1 was a Sunday, so its first Monday-based row has just one day.
check(["-m", "9", "2024"], month_text(monday, 9))
check(["--monday", "2024"], "".join(month_text(monday, m) for m in range(1, 13)))
check(["9", "2024"], month_text(calendar.TextCalendar(calendar.SUNDAY), 9))
