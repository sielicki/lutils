# SPDX-License-Identifier: Apache-2.0
"""Probe only with signal zero, using this test process's own Linux comm."""

import ctypes
import os
import subprocess
import sys


def check(*args, status=0):
    result = subprocess.run(
        [sys.argv[1], "pkill", *args], capture_output=True, timeout=5
    )
    assert result.returncode == status, (args, result)
    assert result.stdout == b"", (args, result)
    assert bool(result.stderr) == (status != 0), (args, result)


name = f"lpk{os.getpid()}z"
PR_SET_NAME = 15
assert ctypes.CDLL(None).prctl(PR_SET_NAME, name.encode(), 0, 0, 0) == 0
check("-0", "--exact", name)
check("--signal", "0", "-x", name)
check("--signal=0", "--exact", name)
check("--signal=0", "--exact", name[:-1], status=1)
check("--signal", "0", name, status=1)
check("--signal=", "--exact", name, status=1)
