# SPDX-License-Identifier: Apache-2.0
"""Check mountpoint filesystem device numbers on Linux."""
import os
from pathlib import Path
import subprocess
import sys


def check(*args, code=0, output=""):
    result = subprocess.run([sys.argv[1], "mountpoint", *args],
                            capture_output=True, text=True, timeout=15)
    assert (result.returncode, result.stdout, result.stderr) == (code, output, ""), (
        args, result)


for path, flags in [("/", ["-d"]), ("/proc", ["--fs-devno"]),
                    ("/proc/.", ["-qd"]), ("/", ["--quiet", "-d"])]:
    device = os.stat(path).st_dev
    check(*flags, path, output=f"{os.major(device)}:{os.minor(device)}\n")

ordinary = str(Path(__file__).resolve().parent)
check("-d", ordinary, code=32, output=f"{ordinary} is not a mountpoint\n")
check("-dq", ordinary, code=32)
