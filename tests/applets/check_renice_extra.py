# SPDX-License-Identifier: Apache-2.0
"""Check renice long options against a disposable child process."""
import os
import subprocess
import sys


def renice(*args, status=0):
    result = subprocess.run(
        [sys.argv[1], "renice", *args], capture_output=True, timeout=5
    )
    assert result.returncode == status, (args, result.returncode, result.stderr)


with subprocess.Popen(["sleep", "60"]) as child:
    try:
        pid = str(child.pid)
        old = os.getpriority(os.PRIO_PROCESS, child.pid)
        for invalid in ("0", "2147483648", "invalid"):
            renice("--priority", "19", "--pid", pid, invalid, status=1)
            assert os.getpriority(os.PRIO_PROCESS, child.pid) == old
        renice("--priority", "19", "--pid", status=1)
        renice("--priority", "20", "--pid", pid, status=1)
        level = min(old + 1, 19)
        renice("--priority", str(level), "--pid", pid)
        assert os.getpriority(os.PRIO_PROCESS, child.pid) == level
    finally:
        child.terminate()
