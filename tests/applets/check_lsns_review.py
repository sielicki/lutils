# SPDX-License-Identifier: Apache-2.0
"""Check lsns output selection and column diagnostics against util-linux."""
import os
import subprocess
import sys
import time


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=15)
    return result.returncode, result.stdout, result.stderr


for args in (
    ("--output", "BAD"),
    ("-o", "TYPE,bogus,PID"),
    ("--output=PID,Missing",),
    ("-o+nonexistent",),
    ("--output=",),
    ("-o", "TYPE,,PID"),
    ("-o", "TYPE,"),
):
    expected = run("lsns", *args)
    actual = run(sys.argv[1], "lsns", *args)
    assert actual == expected, (args, actual, expected)

# Even with -p, util-linux scans all of /proc. When unrelated tasks exit it
# can fail silently. Retry only that result for these two live TYPE queries.
pid = str(os.getpid())
task = ("-p", pid, "-t", "mnt")
mount = f"/proc/{pid}/ns/mnt"
initial = os.stat(mount)
for args in ((*task, "--output", "type"), (*task, "-oBAD", "-oTYPE")):
    for delay in (0, 0.05, 0.1):
        if delay:
            print(f"Retrying util-linux lsns after silent exit 1 for {args}")
            time.sleep(delay)
        expected = run("lsns", *args)
        assert os.path.samestat(initial, os.stat(mount)), (args, "mount namespace changed")
        if expected != (1, b"", b""):
            break
    actual = run(sys.argv[1], "lsns", *args)
    assert actual == expected == (0, b"TYPE\nmnt\n", b""), (args, actual, expected)

# The single-task implementation reports the requested PID for each namespace.
for option, output in (
    ("--output=pId,TYPE", f"PID TYPE\n{pid} mnt\n"),
    ("-oPID", f"PID\n{pid}\n"),
    ("-o+type", f"TYPE PID TYPE\nmnt {pid} mnt\n"),
):
    result = run(sys.argv[1], "lsns", *task, option)
    assert result == (0, output.encode(), b""), (option, result)

status, lines, errors = run(sys.argv[1], "lsns", "-p", pid, "-oTYPE")
assert (status, errors) == (0, b""), (status, errors)
assert b"mnt" in lines.splitlines() and b"_for_children" not in lines, lines
