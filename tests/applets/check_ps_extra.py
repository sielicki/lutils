# SPDX-License-Identifier: Apache-2.0
"""Check headerless parent PID output for selected Linux processes."""
import os
import subprocess
import sys


def parent_pid(pid):
    return subprocess.run(
        [sys.argv[1], "ps", "-p", str(pid), "-o", "ppid="],
        capture_output=True, text=True, timeout=15,
    )


selected = parent_pid(os.getpid())
assert selected.returncode == 0, selected
reference = subprocess.check_output(
    ["ps", "-p", str(os.getpid()), "-o", "ppid="], text=True, timeout=15,
)
assert selected.stdout == reference, (selected, reference)
assert selected.stdout.lstrip(" ") == f"{os.getppid()}\n", selected
assert selected.stderr == "", selected

missing = parent_pid(999999999)
assert missing.returncode == 1, missing
assert missing.stdout == missing.stderr == "", missing
