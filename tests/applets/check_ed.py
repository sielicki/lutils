# SPDX-License-Identifier: Apache-2.0
"""Invalid ranges and unsupported commands must not modify the input file."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "sample")
    original = b"a\nb\n"
    path.write_bytes(original)
    for script in (b"0d\n", b"2,1p\n", b"3c\nx\n.\n", b"a\nunfinished\n", b"1d\nw\n", b"!date\n"):
        result = subprocess.run([sys.argv[1], "ed", "-s", path], input=script,
                                capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert path.read_bytes() == original
