# SPDX-License-Identifier: Apache-2.0
"""Conflicting directions must fail before the first file is replaced."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "data")
    original = b"mixed\r\nlines\n"
    path.write_bytes(original)
    initial = path.stat()
    for flags in (["-u", "-d"], ["-d", "-u"], ["-ud"], ["-du"]):
        result = subprocess.run([sys.argv[1], "dos2unix", *flags, path],
                                capture_output=True, timeout=5)
        assert result.returncode and result.stderr and not result.stdout, result
        assert path.stat().st_ino == initial.st_ino and path.read_bytes() == original
