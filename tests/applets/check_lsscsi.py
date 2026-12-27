# SPDX-License-Identifier: Apache-2.0
"""Only address entries should appear in the SCSI device listing."""
from pathlib import Path
import re
import subprocess
import sys


devices = Path("/sys/bus/scsi/devices")
p = subprocess.run([sys.argv[1], "lsscsi"], capture_output=True, text=True, timeout=5)
if devices.is_dir():
    assert p.returncode == 0 and not p.stderr, p
    expected = {f"[{d.name}]" for d in devices.iterdir()
                if d.is_dir() and re.fullmatch(r"\d+:\d+:\d+:\d+", d.name)}
    rows = [line.split("\t") for line in p.stdout.splitlines()]
    assert all(len(row) == 5 for row in rows), rows
    assert {row[0] for row in rows} == expected, rows
else:
    assert p.returncode == 1 and p.stderr, p
