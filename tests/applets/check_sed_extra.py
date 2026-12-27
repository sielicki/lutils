# SPDX-License-Identifier: Apache-2.0
"""Check sed's q command, including early exit on an open pipe."""

import subprocess
import sys

sed = [sys.argv[1], "sed"]

for args, data, expected in [
    (["s/b/B/;2q;d"], b"a\nb\nc\n", b"B\n"),
    (["-n", "-e", "p", "-e", "2q"], b"a\nb\nc\n", b"a\nb\n"),
    (["-n", "q;p"], b"a\nb\n", b""),
    (["2q"], b"a\nb", b"a\nb"),
    (["q", "-", "/nonexistent/lutils-sed-missing"], b"a\nb\n", b"a\n"),
]:
    result = subprocess.run([*sed, *args], input=data, capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result

result = subprocess.run([*sed, "1,2q"], input=b"a\nb\n", capture_output=True, timeout=5)
assert result.returncode == 1 and result.stderr and not result.stdout, result

with subprocess.Popen([*sed, "2q"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                      stderr=subprocess.PIPE) as proc:
    try:
        proc.stdin.write(b"a\nb\n")
        proc.stdin.flush()
        # Waiting before closing stdin catches implementations that read to EOF.
        assert proc.wait(timeout=5) == 0, proc.stderr.read()
        assert proc.stdout.read() == b"a\nb\n"
        assert proc.stderr.read() == b""
    finally:
        if proc.poll() is None:
            proc.kill()
