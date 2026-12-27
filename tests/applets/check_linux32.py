# SPDX-License-Identifier: Apache-2.0
"""Run the selected command with only the requested Linux personality."""

import os
import subprocess
import sys


cmd = [sys.argv[1], "linux32"]
probe = "import os; print(os.uname().machine)"
p = subprocess.run([*cmd, sys.executable, "-c", probe], text=True, capture_output=True, timeout=10)
assert not p.returncode and p.stdout and not p.stderr, p
machine = os.uname().machine
if machine == "x86_64":
    assert p.stdout == "i686\n", p
for args in [[], ["--"], ["-R", "true"]]:
    p = subprocess.run([*cmd, *args], capture_output=True, timeout=5)
    assert p.returncode and not p.stdout and p.stderr, p
