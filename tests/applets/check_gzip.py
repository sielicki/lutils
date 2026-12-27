# SPDX-License-Identifier: Apache-2.0
import gzip
from pathlib import Path
import subprocess
import sys
import tempfile


command = [sys.argv[1], "gzip"]
with tempfile.TemporaryDirectory() as work:
    path = Path(work, "data")
    for data in (b"", b"small", bytes(range(256)) * 900):
        path.write_bytes(data)
        for args in ([], ["-c", path]):
            encoded = subprocess.run([*command, *args], input=data, capture_output=True, timeout=10)
            assert encoded.returncode == 0 and not encoded.stderr, encoded
            assert gzip.decompress(encoded.stdout) == data
            decoded = subprocess.run([*command, "-dc"], input=encoded.stdout,
                                     capture_output=True, timeout=10)
            assert (decoded.returncode, decoded.stdout, decoded.stderr) == (0, data, b""), decoded
        assert path.read_bytes() == data
    rejected = subprocess.run([*command, path], capture_output=True, timeout=10)
    assert rejected.returncode != 0 and rejected.stderr and not rejected.stdout
    assert list(Path(work).iterdir()) == [path] and path.read_bytes() == data
    invalid = subprocess.run([*command, "-dc"], input=b"invalid", capture_output=True, timeout=10)
    assert invalid.returncode and invalid.stderr and not invalid.stdout
