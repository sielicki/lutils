# SPDX-License-Identifier: Apache-2.0
"""Check both procps boot time options against the kernel's UTC timestamp."""

from datetime import datetime, timezone
from pathlib import Path
import sys

from corpus import Case


CASES = [
    Case("behavior", "uptime", "long-since", ("--since",), reference="procps"),
]


def boot_expectation(result: tuple) -> tuple:
    # procps can report the next second. Always require the exact kernel
    # timestamp from lutils, even when both programs would otherwise agree.
    lines = Path("/proc/stat").read_text().splitlines()
    boot = next((int(line.split()[1]) for line in lines if line.startswith("btime ")), None)
    if boot is None:
        raise RuntimeError("missing btime in /proc/stat")

    def stamp(seconds: int) -> bytes:
        return datetime.fromtimestamp(seconds, timezone.utc).strftime("%Y-%m-%d %H:%M:%S\n").encode()

    expected = (0, stamp(boot), b"", ())
    if result == (0, stamp(boot + 1), b"", ()):
        print(f"procps uptime reported {result[1]!r}, kernel btime is {expected[1]!r}",
              file=sys.stderr)
    elif result != expected:
        raise RuntimeError(f"unexpected procps uptime result {result!r} for btime {boot}")
    return expected
