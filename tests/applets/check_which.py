# SPDX-License-Identifier: Apache-2.0
"""Control PATH to test lookup order and empty path entries."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    for name in ("first/tool", "tool", "second/tool"):
        path = root / name
        path.parent.mkdir(exist_ok=True)
        path.write_text("not executed")
        path.chmod(0o755)
    for args, expected in ((["tool"], b"first/tool\n"),
                           (["-a", "tool"], b"first/tool\ntool\nsecond/tool\n"),
                           (["./tool"], b"./tool\n")):
        result = subprocess.run([sys.argv[1], "which", *args], cwd=work,
                                env={**os.environ, "PATH": "first::second"},
                                capture_output=True, timeout=5)
        assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
