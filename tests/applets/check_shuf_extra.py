# SPDX-License-Identifier: Apache-2.0
"""Check shuf record boundaries without relying on the order of the sample."""

from collections import Counter
import subprocess
import sys


def check(*args, data=b"", records, count=None, sep=b"\0"):
    proc = subprocess.run([sys.argv[1], "shuf", *args], input=data,
                          capture_output=True, timeout=10)
    parts = proc.stdout.split(sep)
    sample = parts[:-1]
    expected = len(records) if count is None else count
    if (proc.returncode or proc.stderr or parts[-1] or len(sample) != expected
            or Counter(sample) - Counter(records)):
        raise AssertionError(f"{args}: {proc!r}")


check("-z", data=b"one\ntwo\0\0\xff\0last", records=[b"one\ntwo", b"", b"\xff", b"last"])
check("-z", data=b"a\0a\0", records=[b"a", b"a"])
check("-z", records=[])
check("--zero-terminated", "-e", "", "a\nb", records=[b"", b"a\nb"])
check("-z", "-n2", data=b"a\0b\0c\0", records=[b"a", b"b", b"c"], count=2)
check(data=b"a\0b\n\xff", records=[b"a\0b", b"\xff"], sep=b"\n")
