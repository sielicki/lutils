# SPDX-License-Identifier: Apache-2.0
"""Check compressed modules and ignore partial keys and unterminated fields."""
import gzip
import lzma
from pathlib import Path
import subprocess
import sys
import tempfile


data = (b"\x7fELF\x02\x01\x01" + bytes(57) + b"notalias=false\0alias=one=1\0"
        b"alias=two\xff\0alias=truncated")
with tempfile.TemporaryDirectory() as root:
    cmd = [sys.argv[1], "modinfo", "-F", "alias"]
    for ext, encoded in [("", data), (".gz", gzip.compress(data)), (".xz", lzma.compress(data))]:
        path = Path(root, "sample.ko" + ext)
        path.write_bytes(encoded)
        p = subprocess.run([*cmd, path], capture_output=True, timeout=5)
        assert (p.returncode, p.stdout, p.stderr) == (0, b"one=1\ntwo\xff\n", b""), p
