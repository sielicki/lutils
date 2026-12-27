# SPDX-License-Identifier: Apache-2.0
"""Compare delay errors to procps and bound a two-snapshot run."""
import os
import select
import subprocess
import sys
import time


def run(*argv):
    result = subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True,
                            timeout=5, env={**os.environ, "LC_ALL": "C"})
    return result.returncode, result.stdout, result.stderr


for args in [
    ["-d", "invalid"], ["-d1.5"], ["--delay", "2 "], ["--delay=0"],
    ["-d", "-1"], ["-d4294967296"], ["--delay=9223372036854775808"],
    ["-d0", "--delay=1"], ["-d4294967295", "-d", "bad"],
]:
    expected = run("tload", *args)
    actual = run(sys.argv[1], "tload", *args)
    assert expected[0] != 0 and not expected[1] and expected[2], (args, expected)
    assert actual == expected, (args, expected, actual)


start = time.monotonic()
with subprocess.Popen([sys.argv[1], "tload", "-d10", "--delay= +1", "-s2"],
                      stdout=subprocess.PIPE, stdin=subprocess.DEVNULL) as proc:
    try:
        output = b""
        while output.count(b"\n") < 6:
            remaining = max(0, start + 6 - time.monotonic())
            assert select.select([proc.stdout], [], [], remaining)[0], output
            chunk = os.read(proc.stdout.fileno(), 1024)
            assert chunk, output
            output += chunk
        assert time.monotonic() - start >= 0.9, output
        assert [row.split()[0] for row in output.splitlines()[:6]] == [b"1m", b"5m", b"15m"] * 2
    finally:
        proc.kill()
