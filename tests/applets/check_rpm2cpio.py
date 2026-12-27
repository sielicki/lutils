# SPDX-License-Identifier: Apache-2.0
"""Do not allocate from untrusted index counts or print unrecognized payloads."""
import gzip
import subprocess
import sys
from struct import pack


lead = bytes.fromhex("ed ab ee db 03 00") + bytes(90)
magic = bytes.fromhex("8e ad e8 01")
header = magic + bytes(12)
for rpm in (b"", lead + magic, lead + magic + pack(">III", 0, 0xffffffff, 0),
            lead + header + magic + pack(">III", 0, 0, 0xffffffff),
            lead + header * 2 + b"unknown payload",
            lead + header * 2 + b"\x1f\x8b",
            lead + header * 2 + gzip.compress(b"not cpio")):
    result = subprocess.run([sys.argv[1], "rpm2cpio"], input=rpm,
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr and not result.stdout, result
