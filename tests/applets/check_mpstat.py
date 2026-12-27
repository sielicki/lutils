# SPDX-License-Identifier: Apache-2.0
"""Check processor selection and the meaning of each utilization column."""

from pathlib import Path
import subprocess
import sys


def report(*args):
    p = subprocess.run([sys.argv[1], "mpstat", *args], text=True, capture_output=True, timeout=5)
    assert not p.returncode and not p.stderr, p
    lines = p.stdout.splitlines()
    assert lines[2].split()[1:] == [
        "CPU", "%usr", "%nice", "%sys", "%iowait", "%irq", "%soft", "%steal", "%guest", "%idle",
    ], lines
    result = {}
    for line in lines[3:]:
        clock, cpu, *values = line.split()
        values = list(map(float, values))
        assert len(values) == 9 and abs(sum(values) - 100) < 0.05, line
        assert cpu not in result and clock == lines[2].split()[0], line
        result[cpu] = values
    return result


def counters():
    data = {}
    for line in Path("/proc/stat").read_text().splitlines():
        if line.startswith("cpu"):
            key, *fields = line.split()
            u, n, s, i, w, irq, soft, steal, guest = map(int, fields[:9])
            data[key[3:] or "all"] = (u - guest, n, s, w, irq, soft, steal, guest, i)
    return data


before = counters()
actual = report("-P", "ALL")
after = counters()
assert actual.keys() == before.keys() == after.keys()
for cpu, values in actual.items():
    left, right = before[cpu], after[cpu]
    for index, value in enumerate(values):
        # Bound rounding and ticks that passed during sampling.
        low = min(left[index], right[index]) * 100 / max(sum(left), sum(right))
        high = max(left[index], right[index]) * 100 / min(sum(left), sum(right))
        assert low - 0.01 <= value <= high + 0.01, (cpu, index, low, value, high)
assert report().keys() == {"all"}
chosen = list(before)[1:3]
assert report("-u", "-P", ",".join(chosen), "0").keys() == set(chosen)
