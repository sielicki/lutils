# SPDX-License-Identifier: Apache-2.0
"""Compare free's procps option handling and stable parts of memory reports."""
import subprocess
import sys


def run(command, *args):
    result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


reference = ["free"]
applet = [sys.argv[1], "free"]

for args in [
    ("-z",), ("-twz",), ("-w-t",), ("--bad",), ("--ki",), ("--wide=1",),
    ("-mbz",), ("--mega", "-m"), ("-kk",), ("--", "-z"), ("extra",),
    ("-wc",), ("--seconds",), ("-c0",), ("--count=no",), ("-s0",),
    ("--seconds=bad",), ("--help",), ("-wt", "--help", "-z"),
]:
    actual = run(applet, *args)
    expected = run(reference, *args)
    assert actual == expected, (args, actual, expected)

version = run(applet, "-V")
assert version == run(applet, "--version")
assert version[0] == 0 and "lutils" in version[1] and not version[2], version


def capacities(command, *args):
    status, out, err = run(command, *args)
    assert status == 0 and not err, (args, status, err)
    # Usage fluctuates between readings. Compare the headers, row labels,
    # capacities and column counts for each snapshot.
    reports = []
    for snapshot in out.rstrip().split("\n\n"):
        header, *rows = snapshot.splitlines()
        reports.append((header, [(row[0], row[1], len(row)) for row in map(str.split, rows)]))
    return reports


for args in [
    ("--kilo",), ("--mega",), ("--giga",), ("--tera",), ("--peta",),
    ("--tebi",), ("--pebi",), ("--si",), ("--si", "-m"), ("-h",),
    ("--human", "--si"), ("--wid", "--kib", "--"), ("-lvtw",),
    ("--lohi", "--committed", "--count=2", "-s.001"),
]:
    actual = capacities(applet, *args)
    expected = capacities(reference, *args)
    assert actual == expected, (args, actual, expected)

for command in [reference, applet]:
    for args in [("-Lwc2", "--seconds=0,001"), ("--line", "-c", "2", "-s", ".001")]:
        status, out, err = run(command, *args)
        assert status == 0 and not err and len(out.splitlines()) == 2, (args, out, err)
        for line in out.splitlines():
            assert line.split()[::2] == ["SwapUse", "CachUse", "MemUse", "MemFree"], line
            assert all(value.isdigit() for value in line.split()[1::2]), line
