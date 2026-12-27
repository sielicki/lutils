# SPDX-License-Identifier: Apache-2.0
"""Compare procps warnings with signal-zero probes of this test's own comm."""
import ctypes
import os
import subprocess
import sys


def probe(command, *args):
    result = subprocess.run([*command, "pkill", "-0", *args], capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


name = f"lpk{os.getpid():012d}"  # Exactly 15 bytes.
PR_SET_NAME = 15
assert ctypes.CDLL(None).prctl(PR_SET_NAME, name.encode(), 0, 0, 0) == 0
binary = [sys.argv[1]]

assert probe(binary, "-x", name) == (0, b"", b"")
for args in ((name + "x",), ("-x", name + "x"), ("--exact", name[:-1] + "é")):
    expected = probe([], *args)
    assert expected[:2] == (1, b"") and expected[2], (args, expected)
    actual = probe(binary, *args)
    assert actual == expected, (args, expected, actual)

# Neither an implicit match nor a regex matching this comm is allowed.
for args in ((name,), (name + "x?",), ("-x", name[:-1] + ".")):
    status, out, err = probe(binary, *args)
    assert (status, out) == (1, b"") and err and b"15 characters" not in err, (args, err)
