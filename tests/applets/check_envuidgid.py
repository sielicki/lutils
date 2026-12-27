# SPDX-License-Identifier: Apache-2.0
"""UID and GID are child environment overrides, with no credential changes."""

import os
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    cmd = [
        sys.argv[1], "envuidgid", "1234:5678", sys.executable, "-c",
        "import os, sys\n"
        "print(os.geteuid(), os.getegid(), os.environ['UID'], os.environ['GID'], *sys.argv[1:])\n"
        "sys.exit(13)",
        "--help", "two words",
    ]
    p = subprocess.run(cmd, capture_output=True, timeout=5, cwd=work,
                       env={**os.environ, "UID": "old", "GID": "old"})
    expected = f"{os.geteuid()} {os.getegid()} 1234 5678 --help two words\n".encode()
    assert (p.returncode, p.stdout, p.stderr) == (13, expected, b""), p
