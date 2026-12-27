# SPDX-License-Identifier: Apache-2.0
"""Check lslocks heading suppression with and without a PID filter."""
import fcntl
import os
import subprocess
import sys
import tempfile


def lslocks(*args, code=0):
    result = subprocess.run(
        [sys.argv[1], "lslocks", *args], capture_output=True, text=True, timeout=15
    )
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout


pid = str(os.getpid())
header = "PID TYPE MODE DEVICE:INODE START END\n"
with tempfile.TemporaryFile() as held:
    fcntl.flock(held, fcntl.LOCK_EX)
    listing = lslocks("-p", pid)
    assert listing.startswith(header + f"{pid} FLOCK WRITE "), listing
    rows = listing[len(header):]
    assert lslocks("-n", "-p", pid) == rows
    assert lslocks("--pid", pid, "--noheadings") == rows
    unfiltered = lslocks("-n")
    assert header not in unfiltered and rows in unfiltered, unfiltered

assert lslocks("--noheadings", "-p", pid) == ""
assert lslocks("-p", "-n", pid, code=1) == ""
