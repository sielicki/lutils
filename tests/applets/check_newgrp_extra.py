# SPDX-License-Identifier: Apache-2.0
"""Check the default group and shell launched by newgrp."""
import os
import pwd
import subprocess
import sys


def newgrp(*args):
    return subprocess.run(
        [sys.argv[1], "newgrp", *args],
        input="id -u\nid -g\nexit 37\n",
        capture_output=True, text=True, timeout=5,
    )


account = pwd.getpwuid(os.getuid())
result = newgrp()
assert result.returncode == 37, result
assert result.stdout == f"{account.pw_uid}\n{account.pw_gid}\n", result

# An explicit empty name or extra operand must not start a shell.
for args in (("",), ("one", "two")):
    result = newgrp(*args)
    assert result.returncode == 1 and result.stderr and not result.stdout, result
