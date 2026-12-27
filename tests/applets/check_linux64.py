# SPDX-License-Identifier: Apache-2.0
"""Run the selected command with only the requested Linux personality."""

import os
import subprocess
import sys
import tempfile


cmd = [sys.argv[1], "linux64"]
probe = "import os; print(os.uname().machine)"
p = subprocess.run([*cmd, sys.executable, "-c", probe], text=True, capture_output=True, timeout=10)
assert not p.returncode and p.stdout and not p.stderr, p
machine = os.uname().machine
assert p.stdout == machine + "\n", p

p = subprocess.run([*cmd, "--help"], text=True, capture_output=True, timeout=5)
assert p.returncode == 0 and p.stdout.startswith("Usage: linux64 ") and not p.stderr, p

# The separator protects even a program name that would normally display help.
with tempfile.TemporaryDirectory() as work:
    os.symlink(sys.executable, os.path.join(work, "--help"))
    env = {**os.environ, "PATH": work + os.pathsep + os.environ["PATH"]}
    probe = "import sys; print(sys.argv[1:]); sys.exit(17)"
    tail = ["--version", "-R", "--", "two words", ""]
    p = subprocess.run([*cmd, "--", "--help", "-c", probe, *tail],
                       env=env, text=True, capture_output=True, timeout=10)
    assert (p.returncode, p.stdout, p.stderr) == (17, repr(tail) + "\n", ""), p

for args, message in [([], "missing command"), (["--"], "missing command"),
                      (["-R", "true"], "unsupported option")]:
    p = subprocess.run([*cmd, *args], text=True, capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (1, "", f"linux64: {message}\n"), p
