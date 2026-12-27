# SPDX-License-Identifier: Apache-2.0
"""Cross-check RTC rendering against UTC and forbid clock updates."""
from pathlib import Path
import subprocess
import sys
import tempfile
import time


with tempfile.TemporaryDirectory() as root:
    rtc = Path(root, "sys/class/rtc/rtc0/since_epoch")
    rtc.parent.mkdir(parents=True)
    cmd = [sys.argv[1], "hwclock", "--sysroot", root]
    for seconds in [951827696, 1700000000, 2147483648]:
        rtc.write_text(f"{seconds}\n")
        p = subprocess.run([*cmd, "--show", "--utc"], capture_output=True,
                           text=True, timeout=5, check=True)
        expected = time.asctime(time.gmtime(seconds)) + "  0.000000 seconds\n"
        assert p.stdout == expected and not p.stderr, p
    for args in [["-s"], ["-w"], ["--systz"], ["-f", "/dev/rtc0/../rtc0"]]:
        p = subprocess.run([*cmd, *args], capture_output=True, timeout=5)
        assert p.returncode == 1 and p.stderr and not p.stdout, p
    assert rtc.read_text() == "2147483648\n"
    rtc.write_text("bad")
    p = subprocess.run(cmd, capture_output=True, timeout=5)
    assert p.returncode == 1 and p.stderr and not p.stdout, p
