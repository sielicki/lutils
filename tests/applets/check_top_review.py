# SPDX-License-Identifier: Apache-2.0
"""Compare top sort overrides and unknown fields with procps."""
import os
import subprocess
import sys

reference = ["top"]
applet = [sys.argv[1], "top"]


def failure(command, *args):
    result = subprocess.run([*command, *args], capture_output=True, timeout=10)
    assert result.returncode != 0 and not result.stdout and result.stderr, result
    return result.returncode, result.stdout, result.stderr


for options in [("-o", "INVALID"), ("-o", "+bogus"), ("--sort-override=-bogus",)]:
    assert failure(applet, *options) == failure(reference, *options), options


def snapshot(command, pids, *options):
    args = [*command, "-b", "-n", "1", "-p", ",".join(pids), *options]
    output = subprocess.check_output(args, text=True, timeout=10)
    rows = [line.split()[0] for line in output.splitlines()
            if line.split() and line.split()[0].isdigit()]
    assert sorted(rows) == sorted(pids), (args, output)
    return rows


# Keep a child blocked on stdin so both snapshots see the same two tasks.
with subprocess.Popen(["cat"], stdin=subprocess.PIPE) as child:
    pids = [str(os.getpid()), str(child.pid)]
    for options in [("-o", "PID"), ("-o-PID",), ("--sort-override", "+PPID"),
                    ("--sort-override=-COMMAND",), ("-o", "-RES"), ("-o", "+%MEM"),
                    ("-o", "-RES", "-o", "PID")]:
        expected = snapshot(reference, pids, *options)
        assert snapshot(applet, pids, *options) == expected, (options, expected)
