# SPDX-License-Identifier: Apache-2.0
"""Check context on live pipes without supplying EOF to release the reader."""
import select
import subprocess
import sys


for path in ("-", "/dev/stdin"):
    cmd = [sys.argv[1], "grep", "--line-buffered", "-FnC1", "-m1", "hit", path]
    with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, bufsize=0) as proc:
        try:
            proc.stdin.write(b"before\nhit\n")
            expected = b"1-before\n2:hit\n"
            output = b""
            while len(output) < len(expected):
                assert select.select([proc.stdout], [], [], 5)[0], (path, output)
                chunk = proc.stdout.read(len(expected) - len(output))
                assert chunk, (path, output)
                output += chunk
            assert output == expected, (path, output)

            # -m1 must stop immediately after printing the trailing context.
            proc.stdin.write(b"after\n")
            assert proc.wait(timeout=5) == 0
            assert proc.stdout.read() == b"3-after\n"
            assert not proc.stderr.read()
        finally:
            if proc.poll() is None:
                proc.kill()
