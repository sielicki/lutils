# SPDX-License-Identifier: Apache-2.0
"""Exercise inherited values and skip invocation on malformed input."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    directory = Path(work, "env")
    directory.mkdir()
    (directory / "LUTILS_ERASE").write_bytes(b"")
    (directory / "LUTILS_SET").write_bytes(b"new   \nignored")
    (directory / ".ignored").write_bytes(b"\xff")
    args = [sys.argv[1], "envdir", "env", sys.executable, "-c",
            "import os; print(os.getenv('LUTILS_ERASE'), os.getenv('LUTILS_SET'))"]
    result = subprocess.run(args, cwd=work, capture_output=True, timeout=5,
                            env={**os.environ, "LUTILS_ERASE": "old", "LUTILS_SET": "old"})
    assert (result.returncode, result.stdout, result.stderr) == (0, b"None new\n", b""), result
    (directory / "LUTILS_SET").write_bytes(b"bad\x00input")
    result = subprocess.run(args, cwd=work, capture_output=True, timeout=5)
    assert result.returncode and result.stderr and not result.stdout, result
