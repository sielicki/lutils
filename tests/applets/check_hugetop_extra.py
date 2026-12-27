# SPDX-License-Identifier: Apache-2.0
"""Check per-node huge page snapshots against Linux sysfs."""
from pathlib import Path
import subprocess
import sys


def run(*args, code=0):
    result = subprocess.run([sys.argv[1], "hugetop", *args], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout.splitlines()


root = Path("/sys/devices/system/node")
if root.is_dir():
    nodes = sorted(root.glob("node[0-9]*/meminfo"), key=lambda p: int(p.parent.name[4:]))
    # Counters can change between reads. Compare the node and field names in order.
    expected = [line.split(":")[0] for node in nodes
                for line in node.read_text().splitlines() if "Huge" in line]
    assert expected
    for args in [("-n",), ("-o", "-n"), ("--numa", "--once"), ("-on",), ("-no",)]:
        output = run(*args)
        assert [line.split(":")[0] for line in output] == expected, (args, output)
        assert all(line.split(":")[1].split()[0].isdigit() for line in output)
else:
    assert not run("--numa", code=1)

assert not run("--numa", "--unknown", code=1)
