# SPDX-License-Identifier: Apache-2.0
"""Compare grep -I on open pipes with complete and unfinished records."""
import select
import subprocess
import sys


def live_search(command, path, complete):
    with subprocess.Popen([*command, "-IF", "--line-buffered", "match", path],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as proc:
        try:
            emitted = b""
            if complete:
                proc.stdin.write(b"match\n")
                proc.stdin.flush()
                assert select.select([proc.stdout], [], [], 5)[0], command
                emitted = proc.stdout.read1(64)
                assert emitted == b"match\n", (command, emitted)
            # The incomplete line crosses a short read without a newline.
            proc.stdin.write(b"match" + b"x" * 5000 + b"\0")
            proc.stdin.flush()
            if path == "-":
                # grep drains stdin after a binary stop. A named pipe input
                # instead finishes with its writer still open.
                proc.stdin.write(b"other\n" * 65536)
                proc.stdin.close()
            status = proc.wait(timeout=5)
            return status, emitted + proc.stdout.read(), proc.stderr.read()
        finally:
            if proc.poll() is None:
                proc.kill()


for path in ("-", "/dev/stdin"):
    for complete in (False, True):
        expected = live_search(["grep"], path, complete)
        actual = live_search([sys.argv[1], "grep"], path, complete)
        assert actual == expected, (path, complete, expected, actual)
