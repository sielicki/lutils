# SPDX-License-Identifier: Apache-2.0
"""Compare vmstat summary rows with procps, allowing for live counters."""

import subprocess
import sys


def summary(*command):
    result = subprocess.run(command, capture_output=True, text=True, timeout=15)
    assert result.returncode == 0 and not result.stderr, result
    counters = {}
    for line in result.stdout.splitlines():
        value, label = line.split(maxsplit=1)
        assert label not in counters and line == f"{int(value):13d} {label}", line
        counters[label] = int(value)
    return counters


for option in ("-s", "--stats"):
    before = summary("vmstat", option)
    actual = summary(sys.argv[1], "vmstat", option)
    after = summary("vmstat", option)
    assert list(actual) == list(before) == list(after), (option, actual, before, after)
    for key in ("K total memory", "K total swap", "boot time"):
        assert actual[key] == before[key] == after[key], (option, key, actual, before, after)
    assert actual["K total swap"] == actual["K used swap"] + actual["K free swap"]
    for key in ("idle cpu ticks", "system cpu ticks", "K paged in", "K paged out",
                "pages swapped in", "pages swapped out", "interrupts",
                "CPU context switches", "forks"):
        assert before[key] <= actual[key] <= after[key], (option, key, actual, before, after)
