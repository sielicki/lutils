# SPDX-License-Identifier: Apache-2.0
"""Compare explicit lslocks column selection and diagnostics with util-linux."""

import fcntl
import os
import subprocess
import sys
import tempfile


def compare(*args, code=0):
    def run(*command):
        result = subprocess.run([*command, *args], capture_output=True, timeout=15)
        return result.returncode, result.stdout, result.stderr

    expected = run("lslocks")
    actual = run(sys.argv[1], "lslocks")
    assert expected[0] == code and actual == expected, (args, expected, actual)
    return actual[1]


compare("--output", "BAD", code=1)
compare("-o", "PID,NoSuchField,TYPE", code=1)
compare("--output=PID,,MODE", code=1)

pid = str(os.getpid())
with tempfile.TemporaryFile() as held:
    fcntl.flock(held, fcntl.LOCK_EX)
    assert compare("-p", pid, "--output", "type,PID,Mode,M,INODE,START,END")
    assert compare("-n", "--output=MODE,PID,TYPE", "--pid", pid)
    assert compare("-p", pid, "-oPID,PID")

assert compare("-p", pid, "-o", "TYPE,PID") == b""
