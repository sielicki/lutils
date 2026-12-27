# SPDX-License-Identifier: Apache-2.0
"""Check raw cwd targets for a live process, even after directory removal."""
import os
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=10)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as root:
    cwd = os.fsencode(root) + b"/gone-\xff"
    os.mkdir(cwd)
    # Keep a disposable process in the directory until its stdin closes.
    with subprocess.Popen(["cat"], cwd=cwd, stdin=subprocess.PIPE) as child:
        pid = str(child.pid)
        os.rmdir(cwd)
        expected = run("pwdx", pid)
        assert expected == (0, pid.encode() + b": " + cwd + b" (deleted)\n", b""), expected
        actual = run(sys.argv[1], "pwdx", pid)
        assert actual == expected, (expected, actual)

        mixed = run(sys.argv[1], "pwdx", "999999999", pid)
        assert mixed == (1, expected[1], b"999999999: No such process\n"), mixed
