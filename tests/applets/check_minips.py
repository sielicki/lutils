# SPDX-License-Identifier: Apache-2.0
"""Check the minips alias against a known child."""
import os
from pathlib import Path
import subprocess
import sys


with subprocess.Popen(["sleep", "30"]) as child:
    try:
        proc = Path("/proc", str(child.pid))
        for field, expected in [("pid", str(child.pid)), ("ppid", str(os.getpid())),
                                ("comm", (proc / "comm").read_text().strip())]:
            result = subprocess.run(
                [sys.argv[1], "minips", "-p", str(child.pid), "-o", field + "="],
                capture_output=True, text=True, timeout=5)
            assert (result.returncode, result.stdout, result.stderr) == (0, expected + "\n", ""), result
    finally:
        child.terminate()
