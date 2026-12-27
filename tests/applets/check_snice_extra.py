# SPDX-License-Identifier: Apache-2.0
"""Check snice previews against a private child process."""
import os
import subprocess
import sys


def snice(*args):
    return subprocess.run(
        [sys.argv[1], "snice", *args], capture_output=True, text=True, timeout=5
    )


with subprocess.Popen(["sleep", "60"]) as child:
    try:
        pid = str(child.pid)
        original = os.getpriority(os.PRIO_PROCESS, child.pid)
        for args in [("-n",), ("+19", "--no-action")]:
            result = snice(*args, "-p", pid)
            assert result.returncode == 0, result
            assert result.stdout == f"{pid}\n" and not result.stderr, result
            assert os.getpriority(os.PRIO_PROCESS, child.pid) == original

        for args in [("+21", "-n", "-p", pid), ("--no-action", "-p", "0")]:
            result = snice(*args)
            assert result.returncode == 1, result
            assert not result.stdout and result.stderr, result
        assert child.poll() is None
        assert os.getpriority(os.PRIO_PROCESS, child.pid) == original
    finally:
        child.terminate()
