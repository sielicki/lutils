# SPDX-License-Identifier: Apache-2.0
"""Check explicit xargs delimiters against GNU findutils on Linux."""

import subprocess
import sys


def run(command, data, *args):
    result = subprocess.run([*command, *args], input=data, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


lutils = [sys.argv[1], "xargs"]


def compare(data, *args):
    expected = run(["/usr/bin/xargs"], data, *args)
    actual = run(lutils, data, *args)
    assert expected[0] == 0 and actual == expected, (args, expected, actual)


compare(b"x\ny\n", "-d", "x")
compare(b",a b,,'quote,back\\slash,\n,", "-d,", "-n", "2", "printf", "[%s|%s]\\n")
compare(b"first\nlast line", r"--delimiter=\n", "printf", "<%s>\\n")
compare(b"one,two", "--delimiter", r"\054", "printf", "<%s>\\n")
compare(b"one:two:", "-d", r"\x3a", "-I", "{}", "printf", "<%s>\\n", "{}")
compare(b"one\0two\0", "-d", r"\0", "printf", "<%s>\\n")
compare(b"", "-d", ",", "-r", "printf", "unexpected")

# Reject ambiguous arguments before starting a child.
for data, delim in [(b"value", "ab"), (b"value", r"\x"), (b"name\0suffix", ",")]:
    status, out, err = run(lutils, data, "-d", delim, "printf", "unexpected")
    assert status == 1 and not out and err, (data, delim, status, out, err)
