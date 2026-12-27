# SPDX-License-Identifier: Apache-2.0
"""Compare wide memory columns and grouped free options with procps."""
import subprocess
import sys


def report(command, *args):
    result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=15)
    assert result.returncode == 0 and not result.stderr, (command, args, result)
    header, *rows = [line.split() for line in result.stdout.splitlines()]
    assert len(rows[0]) == len(header) + 1, rows
    if "--bytes" in args:
        values = dict(zip(header, map(int, rows[0][1:])))
        assert values["buffers"] % 1024 == values["cache"] % 1024 == 0, values
        assert values["used"] + values["available"] == values["total"], values
    # Only capacities are stable across separate snapshots.
    return header, [(row[0], len(row), int(row[1])) for row in rows]


for options in [("-w",), ("--wide", "--bytes", "--total"), ("-wtm",), ("-twk",), ("-mt",)]:
    expected = report(["free"], *options)
    actual = report([sys.argv[1], "free"], *options)
    assert actual == expected, (options, actual, expected)

for invalid in ["-wz", "-wmb", "-w-t"]:
    for command in [["free"], [sys.argv[1], "free"]]:
        result = subprocess.run([*command, invalid], capture_output=True, timeout=15)
        assert result.returncode == 1 and not result.stdout and result.stderr, (command, invalid, result)
