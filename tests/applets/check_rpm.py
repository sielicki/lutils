# SPDX-License-Identifier: Apache-2.0
"""The tag store must end before the payload, even for an unterminated string."""
from struct import pack
import subprocess
import sys


lead = bytes.fromhex("ed ab ee db 03 00") + bytes(90)
magic = bytes.fromhex("8e ad e8 01")
signature = magic + bytes(12)
main = magic + pack(">III", 0, 1, 3)
for offset, count in [(0, 1), (3, 1), (0, 0xffffffff)]:
    rpm = lead + signature + main + pack(">IIII", 1000, 6, offset, count) + b"abc\0"
    p = subprocess.run([sys.argv[1], "rpm", "-qp", "-"], input=rpm,
                       capture_output=True, timeout=5)
    assert p.returncode == 1 and not p.stdout and b"RPM" in p.stderr, p
