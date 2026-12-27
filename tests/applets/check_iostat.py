# SPDX-License-Identifier: Apache-2.0
"""Check live reports against independent snapshots of kernel counters."""

from pathlib import Path
import re
import subprocess
import sys


def report(*args):
    p = subprocess.run([sys.argv[1], "iostat", *args], text=True, capture_output=True, timeout=5)
    assert not p.returncode and not p.stderr, p
    return p.stdout.splitlines()


def disks():
    rows = [line.split() for line in Path("/proc/diskstats").read_text().splitlines()]
    return {row[2]: (int(row[5]), int(row[9])) for row in rows if len(row) >= 10}


lines = report("-ct")
assert re.fullmatch(r"\d\d/\d\d/\d\d \d\d:\d\d:\d\d", lines[2]), lines
assert lines[3].startswith("avg-cpu:") and not any(line.startswith("Device:") for line in lines)
percentages = list(map(float, lines[4].split()))
assert len(percentages) == 6 and all(0 <= x <= 100 for x in percentages)
assert abs(sum(percentages) - 100) <= 0.031, percentages

available = disks()
if available:
    device = max(available, key=lambda d: sum(available[d]))
    for unit, divisor in [("", 1), ("k", 2), ("m", 2048)]:
        before = disks()[device]
        lines = report("-d" + unit, "/dev/" + device)
        after = disks()[device]
        assert lines[2].startswith("Device:") and len(lines) == 5, lines
        name, tps, read, written, read_total, written_total = lines[3].split()
        assert name == device and min(map(float, [tps, read, written])) >= 0, lines
        for lo, value, hi in zip(before, [read_total, written_total], after):
            assert lo // divisor <= int(value) <= hi // divisor, (lo, value, hi, divisor)

p = subprocess.run([sys.argv[1], "iostat", "-km"], capture_output=True, timeout=5)
assert p.returncode and p.stderr and not p.stdout, p
