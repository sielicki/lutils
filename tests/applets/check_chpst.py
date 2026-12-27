# SPDX-License-Identifier: Apache-2.0
"""Exercise an isolated session and verify invalid options never launch a command."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp, "env")
    folder.mkdir()
    (folder / "LUTILS_TEST").write_bytes(b"child\n")
    command = [sys.argv[1], "chpst"]
    probe = ("import os, sys\n"
             "print(os.geteuid(), os.getegid(), os.getsid(0) == os.getpid(), os.environ['LUTILS_TEST'])\n"
             "sys.exit(14)")
    p = subprocess.run([*command, "-P", "-e", "env", sys.executable, "-c", probe],
                       cwd=tmp, env={**os.environ, "LUTILS_TEST": "parent"},
                       capture_output=True, timeout=10)
    expected = f"{os.geteuid()} {os.getegid()} True child\n".encode()
    assert (p.returncode, p.stdout, p.stderr) == (14, expected, b""), p
    for flags in [["-u", "root"], ["-e", "missing"], ["-/", "env"]]:
        p = subprocess.run([*command, *flags, "sh", "-c", "touch ran"],
                           cwd=tmp, capture_output=True, timeout=5)
        assert p.returncode and p.stderr and not Path(tmp, "ran").exists(), p
