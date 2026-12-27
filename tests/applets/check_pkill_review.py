# SPDX-License-Identifier: Apache-2.0
"""An option-like comm must require an explicit end of options."""

import ctypes
import os
import subprocess
import sys


def probe(*args):
    return subprocess.run(
        [sys.argv[1], "pkill", "-0", "-x", *args], capture_output=True, timeout=5
    )


# Only probe this process, with a unique Linux comm and signal zero.
name = f"--lpk{os.getpid()}"
PR_SET_NAME = 15
assert ctypes.CDLL(None).prctl(PR_SET_NAME, name.encode(), 0, 0, 0) == 0

for args in [(name,), ("--",), ("--", name, "extra")]:
    result = probe(*args)
    assert result.returncode == 1 and not result.stdout and result.stderr, result

result = probe("--", name)
reference = subprocess.run(
    ["pkill", "-0", "-x", "--", name], capture_output=True, timeout=5
)
assert (reference.returncode, reference.stdout, reference.stderr) == (0, b"", b""), reference
assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), result
