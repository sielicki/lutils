# SPDX-License-Identifier: Apache-2.0
"""Reject invalid timing streams before replaying any earlier records."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / "session").write_bytes(b"data")
    for timing, speed in (("0 1\n-1 1", "1"), ("0 3\n0 2", "1"),
                          ("0 2\ninvalid", "1"), ("0 1", "0"), ("0 1", "1.2.3")):
        (root / "timing").write_text(timing)
        result = subprocess.run([sys.argv[1], "scriptreplay", "timing", "session", speed],
                                cwd=root, capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
