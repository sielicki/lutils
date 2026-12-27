# SPDX-License-Identifier: Apache-2.0
"""Reject unsupported syntax before consuming records or writing output."""
import select
import subprocess
import sys


for args in (["{printNR}"], ["{print $-1}"], ["{print $1,}"], ["{print $2"], ["{print $1} {print}"],
             ["-F", "::", "{print}"], ["{print $0 > file}"], ["{system(\"date\")}"]):
    result = subprocess.run([sys.argv[1], "awk", *args], input=b"one two\n",
                            capture_output=True, timeout=5)
    assert result.returncode == 1 and result.stderr and not result.stdout, result


# Records crossing a read boundary retain their bytes. A live sender does
# not need to close the pipe to receive the first selected field.
with subprocess.Popen([sys.argv[1], "awk", "{print $2}"], stdin=subprocess.PIPE,
                      stdout=subprocess.PIPE, stderr=subprocess.PIPE) as stream:
    stream.stdin.write(b"x" * 5000 + b" \xff\n")
    stream.stdin.flush()
    if not select.select([stream.stdout], [], [], 5)[0]:
        stream.kill()
        raise AssertionError("awk waited for EOF before printing a complete record")
    first = stream.stdout.read1(64)
    out, err = stream.communicate(b"a b", timeout=5)
    assert (stream.returncode, first, out, err) == (0, b"\xff\n", b"b\n", b"")
