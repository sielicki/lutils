# SPDX-License-Identifier: Apache-2.0
import bz2
from pathlib import Path
import random
import subprocess
import sys
import tempfile


command = [sys.argv[1], "bzip2"]
with tempfile.TemporaryDirectory() as work:
    path = Path(work, "data")
    # A 255-byte run of 0xfb encodes to five identical bytes. Four-byte runs
    # give maximum expansion and exercise the boundary between adjacent blocks.
    for data in (b"", b"small", b"\xfb" * 255, b"a" * 256 + b"b" * 511,
                 b"aaaabbbb" * 8192 + b"end", random.Random(42).randbytes(4093),
                 bytes(range(256)) * 900):
        path.write_bytes(data)
        for args in ([], ["-c", path]):
            encoded = subprocess.run([*command, *args], input=data, capture_output=True, timeout=10)
            assert encoded.returncode == 0 and not encoded.stderr, encoded
            assert bz2.decompress(encoded.stdout) == data
            decoded = subprocess.run([*command, "-dc"], input=encoded.stdout,
                                     capture_output=True, timeout=10)
            assert (decoded.returncode, decoded.stdout, decoded.stderr) == (0, data, b""), decoded
        assert path.read_bytes() == data
    dest = path.with_suffix(".bz2")
    dest.write_bytes(b"existing")
    rejected = subprocess.run([*command, path], capture_output=True, timeout=10)
    assert rejected.returncode != 0 and rejected.stderr and not rejected.stdout
    assert dest.read_bytes() == b"existing"
    dest.unlink()
    assert list(Path(work).iterdir()) == [path] and path.read_bytes() == data
    invalid = subprocess.run([*command, "-dc"], input=b"invalid", capture_output=True, timeout=10)
    assert invalid.returncode and invalid.stderr and not invalid.stdout
