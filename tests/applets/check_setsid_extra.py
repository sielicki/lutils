# SPDX-License-Identifier: Apache-2.0
"""Check forced and automatic forks without relying on timing or orphan parent IDs."""

import subprocess
import sys

probe = """
import os, sys
sys.stdin.read()
print(os.getpid(), os.getsid(0), sys.argv[1])
sys.exit(37)
"""


def check(options, *, leader=False, forked=True):
    command = [sys.argv[1], "setsid", *options, sys.executable, "-c", probe, "--fork"]
    with subprocess.Popen(
        command, start_new_session=leader, stdin=subprocess.PIPE,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
    ) as launcher:
        if forked:
            # The child blocks on stdin until the launcher has returned.
            assert launcher.wait(timeout=5) == 0
        out, err = launcher.communicate(timeout=5)
        assert launcher.returncode == (0 if forked else 37), (launcher.returncode, err)
        assert not err, err
        pid, sid, arg = out.split()
        assert pid == sid and arg == "--fork", out
        assert (int(pid) != launcher.pid) == forked, (launcher.pid, out)


check(["-f"])
check(["--fork", "--"])
check([], leader=True)
check([], forked=False)
