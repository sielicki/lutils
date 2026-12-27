# SPDX-License-Identifier: Apache-2.0
"""Observe stable module identities while allowing live reference counts to change."""
from pathlib import Path
import subprocess
import sys
import tempfile


def modules(data):
    return {tuple(line.split()[:2]) for line in data.splitlines()}


path = Path("/proc/modules")
cmd = [sys.argv[1], "lsmod"]
before = modules(path.read_bytes())
p = subprocess.run(cmd, capture_output=True, timeout=5)
after = modules(path.read_bytes())
assert p.returncode == 0 and not p.stderr, p
assert before & after <= modules(p.stdout) <= before | after, p.stdout

with tempfile.TemporaryDirectory() as root:
    p = subprocess.run([*cmd, "--sysroot", root], capture_output=True, timeout=5)
    assert p.returncode == 1 and not p.stdout and p.stderr, p
