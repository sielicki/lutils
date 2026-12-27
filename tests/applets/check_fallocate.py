# SPDX-License-Identifier: Apache-2.0
"""Check real allocation and reject invalid ranges before file creation."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "out"
    for args in [("-l0",), ("-l-1",), ("-l1", "-o9223372036854775807"),
                 ("-l18446744073709551617",), ("-l4", "-p")]:
        p = subprocess.run([sys.argv[1], "fallocate", *args, path],
                           capture_output=True, timeout=5)
        assert p.returncode == 1 and p.stderr and not path.exists(), p
    subprocess.run([sys.argv[1], "fallocate", "-l4k", path], check=True, timeout=5)
    assert path.stat().st_blocks > 0 and path.read_bytes() == bytes(4096)
