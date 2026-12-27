# SPDX-License-Identifier: Apache-2.0
"""Check lsns output selection and column diagnostics against util-linux."""
import os
import subprocess
import sys


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=15)
    return result.returncode, result.stdout, result.stderr


pid = str(os.getpid())
task = ("-p", pid, "-t", "mnt")
for args in (
    ("--output", "BAD"),
    ("-o", "TYPE,bogus,PID"),
    ("--output=PID,Missing",),
    ("-o+nonexistent",),
    ("--output=",),
    ("-o", "TYPE,,PID"),
    ("-o", "TYPE,"),
    (*task, "--output", "type"),
    (*task, "-oBAD", "-oTYPE"),
):
    expected = run("lsns", *args)
    actual = run(sys.argv[1], "lsns", *args)
    assert actual == expected, (args, actual, expected)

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
