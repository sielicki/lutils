# SPDX-License-Identifier: Apache-2.0
"""A dry-run failure must leave the original tree untouched."""
from pathlib import Path
import subprocess
import sys
import tempfile


header = b"--- old\n+++ text\n"
change = b"@@ -1 +1 @@\n-old\n+new\n"
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "text")
    original = b"old\n"
    path.write_bytes(original)
    link = Path(tmp, "link")
    link.symlink_to(tmp, target_is_directory=True)
    for args, patch in (
        ([], header + change),
        (["--dry-run"], header),
        (["--dry-run"], header + change[:-5]),
        (["--dry-run"], header + change.replace(b"-old", b"-bad")),
        (["--dry-run"], header + change.replace(b"+1", b"+2")),
        (["--dry-run"], header + change * 2),
        (["--dry-run"], header.replace(b"text", b"../text") + change),
        (["--dry-run", "-p0"], header.replace(b"text", b"link/text") + change),
    ):
        result = subprocess.run([sys.argv[1], "patch", *args], cwd=tmp, input=patch,
                                capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert set(Path(tmp).iterdir()) == {path, link} and path.read_bytes() == original
