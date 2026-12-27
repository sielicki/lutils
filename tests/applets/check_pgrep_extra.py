# SPDX-License-Identifier: Apache-2.0
"""Check pgrep parent filtering against a known child on Linux."""
import os
import subprocess
import sys


def pgrep(*args, code=0):
    result = subprocess.run([sys.argv[1], "pgrep", *args], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == code, (args, result)
    return result.stdout


# cat waits for EOF until the context manager closes its input.
with subprocess.Popen(["cat"], stdin=subprocess.PIPE) as child:
    parent = str(os.getpid())
    pid = str(child.pid)
    assert pgrep("-P", parent) == f"{pid}\n"
    assert pgrep("-x", "--parent", f"{pid},{parent}", "-l", "cat") == f"{pid} cat\n"
    assert pgrep("-P", pid, "-c", "cat", code=1) == "0\n"
    assert pgrep("-P", parent, "-x", "ca", code=1) == ""
    assert pgrep("-P", f"{parent},bad", code=1) == ""
