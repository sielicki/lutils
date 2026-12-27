# SPDX-License-Identifier: Apache-2.0
"""Compare keyword alignment and whole-word clipping with GNU ptx."""

import subprocess
import sys


def output(command, data):
    proc = subprocess.run(command, input=data, capture_output=True, timeout=10)
    return proc.returncode, proc.stdout, proc.stderr


for args, data in [
    ([], b"one two\n"),
    ([], b"zebra apple orange pear\n"),
    (["-w", "17"], b"one two\n"),
    (["-w", "16"], b"longword short\n"),
]:
    expected = output(["ptx", *args], data)
    actual = output([sys.argv[1], "ptx", *args], data)
    if actual != expected:
        raise AssertionError(f"{args} {data!r}: {actual!r} != {expected!r}")
