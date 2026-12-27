# SPDX-License-Identifier: Apache-2.0
"""Check missing processes and mixed PID lists without reading other tasks."""
import subprocess
import sys


def pmap(*args):
    return subprocess.run([sys.argv[1], "pmap", *args], capture_output=True, timeout=15)


# Valid pid_t values above Linux's PID limit.
missing = "999999999"
for args in [(missing,), ("-q", missing, "2147483647")]:
    ref = subprocess.run(["pmap", *args], capture_output=True, timeout=15)
    result = pmap(*args)
    assert (result.returncode, result.stdout, result.stderr) == (
        ref.returncode, ref.stdout, ref.stderr
    ), (result, ref)

for args in [(missing, "self"), ("self", missing), ("-q", "self", missing, "self")]:
    result = pmap(*args)
    assert (result.returncode, result.stderr) == (42, b""), result
    assert result.stdout.count(b"[stack]") == args.count("self"), args
    assert missing.encode() + b":" not in result.stdout, args

for invalid in ("0", "2147483648", "invalid"):
    result = pmap("self", invalid)
    assert result.returncode == 1 and not result.stdout and result.stderr, invalid
