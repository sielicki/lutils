# SPDX-License-Identifier: Apache-2.0
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(directory, code):
    result = subprocess.run([sys.argv[1], "svok", directory], capture_output=True, timeout=5)
    assert result.returncode == code and not result.stdout, result
    assert bool(result.stderr) == (code == 111), result


with tempfile.TemporaryDirectory() as root:
    check(Path(root, "missing"), 111)
    pipe = Path(root, "supervise", "ok")
    pipe.parent.mkdir()
    os.mkfifo(pipe)
    check(root, 100)
    reader = os.open(pipe, os.O_RDONLY | os.O_NONBLOCK)
    try:
        check(root, 0)
    finally:
        os.close(reader)
    check(root, 100)
