# SPDX-License-Identifier: Apache-2.0
"""Check signal lookups without sending any signals."""

import signal
import subprocess
import sys


def lookup(*args, status=0):
    result = subprocess.run(
        [sys.argv[1], "kill", *args], capture_output=True, text=True, timeout=5,
    )
    assert result.returncode == status, (args, result)
    assert bool(result.stderr) == bool(status), (args, result)
    return result.stdout


names = lookup("-l").split()
assert len(names) == 31
for number, name in enumerate(names, 1):
    assert getattr(signal, f"SIG{name}") == number
    assert lookup("-l", str(number)) == name + "\n"
    assert lookup("-l", name) == f"{number}\n"

assert lookup("--list", "sigterm") == "15\n"
assert lookup("-l", "137") == "KILL\n"
for invalid in ("NO_SUCH_SIGNAL", "0", "128", "999"):
    assert lookup("-l", invalid, status=1) == ""
assert lookup("-l", "HUP", "INT", status=1) == ""
