# SPDX-License-Identifier: Apache-2.0
"""Check hexdump's long display options and repeated-row handling."""

import subprocess
import sys


def dump(*args, data):
    result = subprocess.run([sys.argv[1], "hexdump", *args], input=data,
                            capture_output=True, timeout=10)
    if result.returncode or result.stderr:
        raise AssertionError(result)
    return result.stdout


repeated = b"abcdefghijklmnop" * 2
row = b"  61 62 63 64 65 66 67 68  69 6a 6b 6c 6d 6e 6f 70  |abcdefghijklmnop|\n"
first = b"00000000" + row
assert dump("--canonical", data=repeated) == first + b"*\n00000020\n"
assert dump("-C", "--no-squeezing", data=repeated) == (
    first + b"00000010" + row + b"00000020\n"
)

binary = bytes(range(15)) + b"\xff"
for long_flag, short_flag in [("--one-byte-octal", "-b"), ("--two-bytes-hex", "-x")]:
    assert dump(long_flag, data=binary) == dump(short_flag, data=binary)
