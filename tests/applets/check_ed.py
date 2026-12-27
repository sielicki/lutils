# SPDX-License-Identifier: Apache-2.0
"""Edits stay in memory and rejected writes cannot touch either file."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "sample")
    copy = Path(tmp, "copy")
    original = b"a\nb\n"
    path.write_bytes(original)

    def ed(script):
        result = subprocess.run([sys.argv[1], "ed", "-s", path], input=script,
                                capture_output=True, timeout=5)
        assert path.read_bytes() == original
        assert not copy.exists()
        return result

    for script in (b"0d\n", b"2,1p\n", b"3c\nx\n.\n", b"a\nunfinished\n", b"1d\nw\n",
                   b"1,$w " + bytes(copy) + b"\n", b"!date\n"):
        result = ed(script)
        assert result.returncode == 1 and result.stderr and not result.stdout, result

    # Deleting the final line moves the cursor to the new last line.
    result = ed(b"1a\n\x00\xff\n.\n$d\n.p\nq\n")
    assert (result.returncode, result.stdout, result.stderr) == (0, b"\x00\xff\n", b""), result
