# SPDX-License-Identifier: Apache-2.0
"""Compare grep -I on open pipes with complete and unfinished records."""
import select
import subprocess
import sys


def live_search(command, complete):
    with subprocess.Popen([*command, "-IF", "--line-buffered", "match"],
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
            # The incomplete line crosses a short read. Neither its newline
            # nor EOF will arrive, so detecting the NUL must stop the search.
            proc.stdin.write(b"match" + b"x" * 5000 + b"\0")
            proc.stdin.flush()
            status = proc.wait(timeout=5)
            return status, emitted + proc.stdout.read(), proc.stderr.read()
        finally:
            if proc.poll() is None:
                proc.kill()


for complete in (False, True):
    expected = live_search(["grep"], complete)
    actual = live_search([sys.argv[1], "grep"], complete)
    assert actual == expected, (complete, expected, actual)
