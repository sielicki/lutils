# SPDX-License-Identifier: Apache-2.0
"""Verify raw runlevel bytes and the unknown status on a private database."""
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as root:
    path = Path(root, "utmp")
    for prev, current, expected in [(0, "S", b"N S\n"), (ord("S"), "2", b"S 2\n")]:
        data = struct.pack("=hxxi", 1, prev * 256 + ord(current)).ljust(512, b"\0")
        path.write_bytes(data)
        p = subprocess.run([sys.argv[1], "runlevel", path], capture_output=True, timeout=5)
        assert (p.returncode, p.stdout, p.stderr) == (0, expected, b""), p
        assert path.read_bytes() == data
    path.write_bytes(b"")
    p = subprocess.run([sys.argv[1], "runlevel", path], capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (1, b"unknown\n", b""), p
