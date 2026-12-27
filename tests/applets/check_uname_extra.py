# SPDX-License-Identifier: Apache-2.0
"""Check operating-system selection and field order on Linux."""
import os
import subprocess
import sys


def uname(*args):
    result = subprocess.run(
        [sys.argv[1], "uname", *args], capture_output=True, text=True, timeout=15
    )
    assert result.returncode == 0 and not result.stderr, (args, result)
    return result.stdout


assert uname("-o") == "GNU/Linux\n"
assert uname("--operating-system") == "GNU/Linux\n"
assert uname("-os", "--operating-system") == f"{os.uname().sysname} GNU/Linux\n"
assert uname("-ao") == uname("--all")
