"""Check the week origin and line breaks against Python's Gregorian calendar."""

import calendar
import subprocess
import sys


def check(args, expected):
    proc = subprocess.run([sys.argv[1], "cal", *args], capture_output=True, timeout=10)
    if (proc.returncode, proc.stdout, proc.stderr) != (0, expected.encode(), b""):
        raise AssertionError(f"{args}: {proc!r}")


monday = calendar.TextCalendar(calendar.MONDAY)
# September 1 was a Sunday, so its first Monday-based row has just one day.
check(["-m", "9", "2024"], monday.formatmonth(2024, 9))
check(["--monday", "2024"], "".join(monday.formatmonth(2024, m) for m in range(1, 13)))
check(["9", "2024"], calendar.TextCalendar(calendar.SUNDAY).formatmonth(2024, 9))
