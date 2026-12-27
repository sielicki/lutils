# SPDX-License-Identifier: Apache-2.0
"""Exercise aliases supplied by the host without touching the device contents."""

from pathlib import Path
import subprocess
import sys


for kind in ("uuid", "label"):
    folder = Path("/dev/disk/by-" + kind)
    if not folder.is_dir():
        continue
    for link in folder.iterdir():
        if not link.exists() or "\\" in link.name or not link.name.isascii():
            continue
        value = link.name.swapcase() if kind == "uuid" else link.name
        p = subprocess.run([sys.argv[1], "findfs", f"{kind.upper()}={value}"],
                           capture_output=True, text=True, timeout=5)
        assert (p.returncode, p.stdout, p.stderr) == (0, str(link.resolve()) + "\n", ""), p
        break
