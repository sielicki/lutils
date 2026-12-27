# SPDX-License-Identifier: Apache-2.0
"""Compare process-name warnings and empty results with Linux procps."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path


def check(*args):
    def run(*command):
        result = subprocess.run([*command, *args], capture_output=True, timeout=15)
        return result.returncode, result.stdout, result.stderr

    expected = run("pgrep")
    actual = run(sys.argv[1], "pgrep")
    assert actual == expected, (args, expected, actual)


# Keep a single child alive so even an empty regex has a stable result.
with subprocess.Popen(["cat"], stdin=subprocess.PIPE):
    parent = str(os.getpid())
    check("-P", parent, "x" * 15)
    check("-P", parent, "x" * 16)
    check("-P", parent, "-c", "é" * 8)
    check("-P", parent, "x" * 15 + "[yz]")
    check("-P", parent, "x" * 15 + r"\|")
    check("-P", parent, "-x", "cat" + "z?" * 7)
    check("-P", parent, "")
    check("-P", parent, "-x", "-c", "")


# Two siblings share a comm name. Only one has the requested PID and argv.
with tempfile.TemporaryDirectory() as tmp, \
        subprocess.Popen(["cat"], stdin=subprocess.PIPE), \
        subprocess.Popen(["cat", "-"], stdin=subprocess.PIPE) as child:
    pidfile = Path(tmp, "child.pid")
    pidfile.write_text(f"{child.pid}\n")
    check("-P", parent, "-F", pidfile, "-x", "cat")
    check("-P", str(child.pid), "-F", pidfile, "-c")
    check("--pidfile", pidfile, "--full", "-l", "-x", "cat -")
    check("-F", pidfile, "-x", "cat -")
    check(f"--pidfile={pidfile}", "-f", "a-pattern-longer-than-comm")
