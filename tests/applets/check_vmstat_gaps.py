# SPDX-License-Identifier: Apache-2.0
"""Check vmstat option diagnostics, memory units and active memory columns."""

import subprocess
import sys


def run(*args, reference=False):
    command = ["vmstat"] if reference else [sys.argv[1], "vmstat"]
    result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


def output(*args, reference=False):
    code, out, err = run(*args, reference=reference)
    assert code == 0 and not err, (args, code, err)
    return out


usage = output("--help")
assert "vmstat [options]" in usage and "--unit" in usage and "--active" in usage
assert output("-sh") == usage
assert output("-V") == output("--version")

for args in [("-z",), ("-sz",), ("--unknown",), ("--stats=1",), ("-sS",), ("--unit",)]:
    # Match the procps diagnostic and print our own supported options.
    code, out, err = run(*args, reference=True)
    assert code == 1 and not out and "\nUsage:\n" in err, (args, code, out, err)
    actual = run(*args)
    assert actual == (code, out, err.splitlines()[0] + "\n" + usage), (args, actual, err)

for args in [("--unit=",), ("-S", "--help"), ("-SX", "-SM", "-s")]:
    expected = run(*args, reference=True)
    assert expected[0] == 1 and not expected[1] and expected[2], (args, expected)
    assert run(*args) == expected, (args, expected)

for args in [
    ("-sSb",), ("-SB", "--stats"), ("-s", "--unit=k"), ("--unit", "K", "-s"),
    ("-sS", "m"), ("-Sk", "-s", "--unit=MiB", "--"),
]:
    expected = output(*args, reference=True).splitlines()
    actual = output(*args).splitlines()
    # Only compare values that cannot change between snapshots.
    labels = [row.split(maxsplit=1)[1] for row in expected]
    assert [row.split(maxsplit=1)[1] for row in actual] == labels, (args, actual, expected)
    for i, label in enumerate(labels):
        if label.endswith((" total memory", " total swap")) or label == "boot time":
            assert actual[i] == expected[i], (args, actual[i], expected[i])

for args in [("-SB",), ("-aSB",), ("--active", "--unit=b")]:
    header, row = output(*args).splitlines()
    expected = output(*args, reference=True).splitlines()[1].split()[:6]
    assert header.split() == expected, (args, header, expected)
    values = list(map(int, row.split()))
    assert len(values) == 6 and all(n % 1024 == 0 for n in values[2:]), (args, row)

assert output("-sfz").split()[1:] == ["forks"]
