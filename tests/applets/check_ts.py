# SPDX-License-Identifier: Apache-2.0
"""A complete line must be visible while the writer keeps the pipe open."""

import os
import select
import subprocess
import sys


with subprocess.Popen([sys.argv[1], "ts", "T"], stdin=subprocess.PIPE,
                      stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
    try:
        proc.stdin.write(b"\xff\x00a\npart")
        proc.stdin.flush()
        expected = b"T \xff\x00a\n"
        seen = b""
        while len(seen) < len(expected):
            ready, _, _ = select.select([proc.stdout], [], [], 5)
            assert ready, "ts waited for further input after a newline"
            chunk = os.read(proc.stdout.fileno(), 4096)
            assert chunk, "ts exited before producing the line"
            seen += chunk
        assert seen == expected, seen
        tail, err = proc.communicate(b"ial\x80", timeout=5)
        assert (proc.returncode, tail, err) == (0, b"T partial\x80", b""), (tail, err)
    finally:
        if proc.poll() is None:
            proc.kill()
