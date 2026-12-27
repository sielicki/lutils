# SPDX-License-Identifier: Apache-2.0
"""Check pwdx process operands and diagnostics on Linux."""
import os
from pathlib import Path
import subprocess
import sys


def check(*args, code=0, stdout="", stderr=""):
    result = subprocess.run([sys.argv[1], "pwdx", *args], capture_output=True,
                            text=True, timeout=10)
    assert (result.returncode, result.stdout, result.stderr) == (code, stdout, stderr), result


pid = str(os.getpid())
proc = f"/proc/{pid}"
cwd = Path.cwd().resolve()
check(proc, pid, stdout=f"{proc}: {cwd}\n{pid}: {cwd}\n")
check("/proc/999999999", pid, code=1, stdout=f"{pid}: {cwd}\n",
      stderr="/proc/999999999: No such process\n")
for invalid in ("/proc/", "/proc/0", "/proc/self", f"{proc}/cwd"):
    check(invalid, code=1, stderr=f"pwdx: invalid process id: {invalid}\n")
