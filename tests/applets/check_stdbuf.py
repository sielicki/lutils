# SPDX-License-Identifier: Apache-2.0
"""Check libc stdout while a child is still running and waiting for input."""

import os
import select
import subprocess
import sys


stdbuf = [sys.argv[1], "stdbuf"]
# Use C stdio to write, then block on a raw read so no implicit flush occurs.
child = """
import ctypes, os, sys
assert os.environ['_STDBUF_I'] == '1024'
assert os.environ['_STDBUF_E'] == '0'
assert sys.argv[2:] == ['--help', 'two words']
ctypes.CDLL(None).printf(sys.argv[1].encode())
assert os.read(0, 1) == b'x'
raise SystemExit(23)
"""

for option, message in [("-o0", "ready"), ("--output=L", "ready\n")]:
    command = [*stdbuf, "-i", "1K", "--error=0", option, "--",
               sys.executable, "-E", "-c", child, message, "--help", "two words"]
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        try:
            readable, _, _ = select.select([proc.stdout], [], [], 5)
            assert readable, f"{option} failed to flush stdout before exit"
            assert os.read(proc.stdout.fileno(), 32) == message.encode()
            proc.stdin.write(b"x")
            proc.stdin.flush()
            assert proc.wait(timeout=5) == 23
        finally:
            if proc.poll() is None:
                proc.kill()

for args in [["-iL", "true"], ["-ofoo", "true"], ["-o0"], ["true"]]:
    result = subprocess.run([*stdbuf, *args], capture_output=True, timeout=5)
    assert result.returncode == 125 and result.stderr, result

result = subprocess.run([*stdbuf, "-o0", "/nonexistent/lutils-absent"],
                        capture_output=True, timeout=5)
assert result.returncode == 127 and result.stderr, result
