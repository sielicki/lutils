# SPDX-License-Identifier: Apache-2.0
import os
import subprocess
import sys


pid = str(os.getpid())
cpus = os.sched_getaffinity(0)
command = [sys.argv[1], "taskset"]
mask = subprocess.run([*command, "-p", pid], capture_output=True, timeout=5)
assert mask.returncode == 0 and not mask.stderr, mask
assert int(mask.stdout.split()[-1], 16) == sum(1 << n for n in cpus), mask
listing = subprocess.run([*command, "-p", "-c", pid], capture_output=True, timeout=5)
assert listing.returncode == 0 and not listing.stderr, listing
actual = set()
for part in listing.stdout.split()[-1].split(b","):
    ends = [int(n) for n in part.split(b"-")]
    actual.update(range(ends[0], ends[-1] + 1))
assert cpus == actual, listing
for args in (["-p", "0"], ["-p", "../self"], ["-p", "1", pid]):
    result = subprocess.run([*command, *args], capture_output=True, timeout=5)
    assert result.returncode and not result.stdout and result.stderr, result
assert os.sched_getaffinity(0) == cpus
