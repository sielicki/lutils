# SPDX-License-Identifier: Apache-2.0
"""Check lsipc heading suppression without creating any IPC objects."""
from pathlib import Path
import subprocess
import sys


def run(*args, code=0):
    result = subprocess.run([sys.argv[1], "lsipc", *args], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout.splitlines()


def data_rows(*tables):
    return [" ".join(line.split()) for table in tables
            for line in Path("/proc/sysvipc", table).read_text().splitlines()[1:]]


assert run("-m")[0] == "[shm]"
assert run("--noheadings", "-m") == data_rows("shm")
assert run("--queues", "--noheadings") == data_rows("msg")
assert run("--noheadings", "-s") == data_rows("sem")
assert run("--noheadings") == data_rows("shm", "msg", "sem")
assert run("-m", "--noheadings", "-q", code=1) == []
