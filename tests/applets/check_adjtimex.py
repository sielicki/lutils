# SPDX-License-Identifier: Apache-2.0
"""Check the unprivileged query against wall time and reject adjustment flags."""
import subprocess
import sys
import time


cmd = [sys.argv[1], "adjtimex"]
before = int(time.time())
p = subprocess.run(cmd, capture_output=True, text=True, timeout=5, check=True)
after = int(time.time())
assert not p.stderr, p
fields = {key.strip(): value.strip() for key, value in
          (line.split(":", 1) for line in p.stdout.splitlines())}
assert len(fields) == 13 and fields["mode"] == "0", fields
assert before <= int(fields["time.tv_sec"]) <= after, fields
assert 0 <= int(fields["time.tv_usec"]) < 1_000_000_000, fields
assert int(fields["-t  tick"].split()[0]) > 0, fields
assert int(fields["return value"].split()[0]) in range(6), fields
for flag in ["-o", "-f", "-p", "-t"]:
    p = subprocess.run([*cmd, flag, "1"], capture_output=True, timeout=5)
    assert p.returncode == 1 and p.stderr and not p.stdout, p
