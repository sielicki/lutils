# SPDX-License-Identifier: Apache-2.0
"""A link survives removal of its original name."""

from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as work:
    original = Path(work, "file")
    alias = Path(work, "alias")
    original.write_bytes(b"keep\0me")
    subprocess.run([sys.argv[1], "link", original, alias], check=True)
    assert alias.samefile(original)
    subprocess.run([sys.argv[1], "unlink", original], check=True)
    assert not original.exists()
    assert alias.read_bytes() == b"keep\0me"
