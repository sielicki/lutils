# SPDX-License-Identifier: Apache-2.0
"""Use only signal zero against this process's unique comm name."""
import ctypes
import os
import subprocess
import sys


name = f"luka{os.getpid()}"
assert ctypes.CDLL(None).prctl(15, name.encode(), 0, 0, 0) == 0
command = [sys.argv[1], "killall", "-0"]
for args in ([name], ["--", name]):
    result = subprocess.run([*command, *args], capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), result
for args in ([name[:-1]], [name, "-q"], ["--"], []):
    result = subprocess.run([*command, *args], capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr and not result.stdout, result
