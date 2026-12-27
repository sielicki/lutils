# SPDX-License-Identifier: Apache-2.0
"""Check uptime's UTC boot timestamp against the Linux kernel."""
from datetime import datetime, timezone
from pathlib import Path
import subprocess
import sys

stat = Path("/proc/stat").read_text().splitlines()
boot = int(next(line.split()[1] for line in stat if line.startswith("btime ")))
expected = datetime.fromtimestamp(boot, timezone.utc).strftime("%Y-%m-%d %H:%M:%S\n")

for option in ("-s", "--since"):
    result = subprocess.run(
        [sys.argv[1], "uptime", option], capture_output=True, text=True, timeout=15
    )
    assert result.returncode == 0, (option, result.returncode, result.stderr)
    assert result.stdout == expected, (option, result.stdout, expected)
    assert not result.stderr, (option, result.stderr)
