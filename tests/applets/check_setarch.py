# SPDX-License-Identifier: Apache-2.0
"""Exercise real command replacement and reject unsupported personality flags."""

import os
import subprocess
import sys


def run(*args):
    return subprocess.run([sys.argv[1], "setarch", *args], capture_output=True, timeout=10)


probe = "import os, sys; print(os.uname().machine, *sys.argv[1:]); sys.exit(17)"
machine = os.uname().machine
p = run("linux64", sys.executable, "-c", probe, "--help", "two words")
assert (p.returncode, p.stdout, p.stderr) == (17, f"{machine} --help two words\n".encode(), b""), p
if machine == "x86_64":
    p = run("linux32", sys.executable, "-c", probe)
    assert (p.returncode, p.stdout, p.stderr) == (17, b"i686\n", b""), p
assert os.uname().machine == machine
for args in [("linux32", "-R", "true"), ("unknown", "true"), ("linux64", "--")]:
    p = run(*args)
    assert p.returncode and p.stderr and not p.stdout, p
