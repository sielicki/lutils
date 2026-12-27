# SPDX-License-Identifier: Apache-2.0
import os
import subprocess
import sys


pid = os.getpid()
priority = os.sched_getparam(pid).sched_priority
policy = os.sched_getscheduler(pid) & ~os.SCHED_RESET_ON_FORK
name = {0: "OTHER", 1: "FIFO", 2: "RR", 3: "BATCH", 4: "ISO", 5: "IDLE", 6: "DEADLINE"}.get(policy, str(policy))
expected = (f"pid {pid}'s current scheduling policy: SCHED_{name}\n"
            f"pid {pid}'s current scheduling priority: {priority}\n").encode()
command = [sys.argv[1], "chrt", "-p"]
result = subprocess.run([*command, str(pid)], capture_output=True, timeout=5)
assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
for invalid in ("self", "0", "99999999999999"):
    result = subprocess.run([*command, invalid], capture_output=True, timeout=5)
    assert result.returncode and not result.stdout and result.stderr, result
