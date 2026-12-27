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
    dest = path.with_suffix(".gz")
    dest.write_bytes(b"existing")
    rejected = subprocess.run([*command, path], capture_output=True, timeout=10)
    assert rejected.returncode != 0 and rejected.stderr and not rejected.stdout
    assert dest.read_bytes() == b"existing"
    dest.unlink()
    assert list(Path(work).iterdir()) == [path] and path.read_bytes() == data
    invalid = subprocess.run([*command, "-dc"], input=b"invalid", capture_output=True, timeout=10)
    assert invalid.returncode and invalid.stderr and not invalid.stdout


valid = gzip.compress(b"hello", mtime=0)
empty = gzip.compress(b"", mtime=0)
bad_crc = valid[:-8] + bytes(4) + valid[-4:]
for data in (b"\x1f\x8b", valid[:-1], bad_crc, valid[:-4] + bytes(4),
             valid + bad_crc, valid + empty[:-1]):
    for flag in ("-t", "-dc"):
        bad = subprocess.run([*command, flag], input=data, capture_output=True, timeout=10)
        assert bad.returncode and bad.stderr and not bad.stdout, bad
for data, expected in ((valid + valid, b"hellohello"), (gzip.compress(valid), valid),
                       (empty * 128 + valid + empty, b"hello")):
    result = subprocess.run([*command, "-dc"], input=data, capture_output=True, timeout=10)
    assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
