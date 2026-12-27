# SPDX-License-Identifier: Apache-2.0
"""Check live USB addresses and IDs from independent uevent data."""
from pathlib import Path
import re
import subprocess
import sys


devices = Path("/sys/bus/usb/devices")
p = subprocess.run([sys.argv[1], "lsusb"], capture_output=True, text=True, timeout=5)
if devices.is_dir():
    assert p.returncode == 0 and not p.stderr, p
    expected = set()
    for path in devices.glob("*/uevent"):
        info = dict(line.split("=", 1) for line in path.read_text().splitlines() if "=" in line)
        if "BUSNUM" in info:
            vid, pid, _ = info["PRODUCT"].split("/")
            expected.add((info["BUSNUM"], info["DEVNUM"], f"{int(vid, 16):04x}:{int(pid, 16):04x}"))
    rows = [re.fullmatch(r"Bus (\d+) Device (\d+): ID ([a-f0-9]+:[a-f0-9]+) .*", line)
            for line in p.stdout.splitlines()]
    assert all(rows) and {row.groups() for row in rows} == expected, (expected, p)
else:
    assert p.returncode == 1 and p.stderr, p
