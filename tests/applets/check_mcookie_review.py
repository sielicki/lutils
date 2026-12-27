# SPDX-License-Identifier: Apache-2.0
"""Check mcookie option validation and keep size limits off the random bytes."""

import re
import subprocess
import sys


def run(*args):
    return subprocess.run(args, capture_output=True, timeout=5)


for flags in [
    ("--max-size", "invalid"), ("--max-size=",), ("-m-1",), ("-m", "1Ki"),
    ("-m", "18446744073709551616"), ("--max-size=16EiB",),
    ("--max-size",), ("-m",), ("-vm", "--help"), ("-m", "--"),
    ("-m0", "--max-size=oops"), ("-v", "--unknown"), ("-v-max-size=1",),
    ("--verbose=yes",), ("-x",),
]:
    reference = run("mcookie", *flags)
    result = run(sys.argv[1], "mcookie", *flags)
    assert result.returncode == reference.returncode == 1, (reference, result)
    assert result.stdout == reference.stdout == b"", (reference, result)
    assert result.stderr == reference.stderr, (reference, result)

for flags in [
    ("-m0",), ("--max-size", "1"), ("--max-size=0.5MiB",),
    ("-m", "0x10"), ("-m18446744073709551615",), ("-m18EB",),
    ("-m1K", "--max-size=0", "--"),
]:
    reference = run("mcookie", *flags)
    result = run(sys.argv[1], "mcookie", *flags)
    assert result.returncode == reference.returncode == 0, (reference, result)
    assert result.stderr == reference.stderr, (reference, result)
    for output in (result.stdout, reference.stdout):
        assert re.fullmatch(rb"[0-9a-f]{32}\n", output), flags

verbose = run(sys.argv[1], "mcookie", "-vm1")
assert verbose.returncode == 0 and re.fullmatch(rb"[0-9a-f]{32}\n", verbose.stdout)
assert verbose.stderr == (
    b"mcookie: --max-size ignored when used without --file\n"
    b"Got 16 bytes from /dev/urandom\n"
)
