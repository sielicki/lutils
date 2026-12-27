# SPDX-License-Identifier: Apache-2.0
"""Check free's combined memory and swap row on Linux."""
from pathlib import Path
import subprocess
import sys


def report(*args):
    result = subprocess.run([sys.argv[1], "free", *args], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == 0, (args, result.stderr)
    return [line.split() for line in result.stdout.splitlines()]


assert len(report()) == 3
total_kib = sum(int(line.split()[1]) for line in Path("/proc/meminfo").read_text().splitlines()
                if line.startswith(("MemTotal:", "SwapTotal:")))

for args, scale in [(("-t",), 1024), (("-b", "--total"), 1), (("-t", "--mebi"), 1024**2)]:
    _, mem, swap, total = report(*args)
    assert (mem[0], swap[0], total[0]) == ("Mem:", "Swap:", "Total:")
    assert len(total) == 4 and int(total[1]) == total_kib * 1024 // scale, total
    # Compare changing counters within one snapshot. MiB conversion can drop a carry.
    for i in range(1, 4):
        summed = int(mem[i]) + int(swap[i])
        assert int(total[i]) - summed in ([0, 1] if scale > 1024 else [0]), (args, mem, swap, total)
