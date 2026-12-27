# SPDX-License-Identifier: Apache-2.0
"""Check read-only mount listings with comma-separated filesystem types."""
from pathlib import Path
import subprocess
import sys


def mount_types(flag, types):
    result = subprocess.run(
        [sys.argv[1], "mount", flag, types],
        check=True, capture_output=True, text=True, timeout=15,
    )
    return [line.rsplit(" type ", 1)[1].split()[0] for line in result.stdout.splitlines()]


kinds = [line.split()[2] for line in Path("/proc/self/mounts").read_text().splitlines()]
expected = [kind for kind in kinds if kind in {"proc", "sysfs"}]
assert set(expected) == {"proc", "sysfs"}
assert mount_types("-t", "sysfs,proc") == expected
assert mount_types("--types", "proc,sysfs,proc") == expected
assert mount_types("-t", "pro,sysf") == []
