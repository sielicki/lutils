# SPDX-License-Identifier: Apache-2.0
"""Exercise lsns namespace type filtering on Linux."""
import os
import subprocess
import sys


def lsns(*args, code=0):
    result = subprocess.run([sys.argv[1], "lsns", *args], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout.splitlines()


pid = str(os.getpid())
assert lsns("-t", "pid", "-p", pid) == ["TYPE PID", f"pid {pid}"]
assert lsns("--task", pid, "--type", "mnt") == ["TYPE PID", f"mnt {pid}"]
assert lsns("--type=pid", "-p", pid, "-tmnt", "-t", "pid") == [
    "TYPE PID", f"mnt {pid}", f"pid {pid}"]
header, row = lsns("--type=uts")
assert header == "TYPE PID" and row.split()[0] == "uts"
for args in (("-t",), ("--type",), ("--type=",), ("-t", "mnt", "-t", "invalid")):
    assert lsns(*args, code=1) == []
