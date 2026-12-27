# SPDX-License-Identifier: Apache-2.0
"""Check live PCI class and vendor/device IDs against kernel uevents."""
from pathlib import Path
import subprocess
import sys


devices = Path("/sys/bus/pci/devices")
p = subprocess.run([sys.argv[1], "lspci"], capture_output=True, text=True, timeout=5)
if devices.is_dir():
    assert p.returncode == 0 and not p.stderr, p
    expected = []
    for path in devices.glob("*/uevent"):
        info = dict(line.split("=", 1) for line in path.read_text().splitlines() if "=" in line)
        slot = info["PCI_SLOT_NAME"].split(":", 1)[1]
        kind = int(info["PCI_CLASS"], 16) >> 8
        expected.append(f"{slot} Class {kind:04x}: {info['PCI_ID'].lower()}")
    assert sorted(p.stdout.splitlines()) == sorted(expected), p
else:
    assert p.returncode == 1 and p.stderr, p
