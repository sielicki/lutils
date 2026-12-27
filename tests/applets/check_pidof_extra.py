# SPDX-License-Identifier: Apache-2.0
"""Check pidof exclusions using two processes with a unique kernel name."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def pidof(*args, code=0):
    result = subprocess.run([sys.argv[1], "pidof", *args], capture_output=True,
                            text=True, timeout=10)
    assert result.returncode == code, (args, result)
    return result.stdout


with tempfile.TemporaryDirectory() as directory:
    # Both copies of cat wait for EOF until their context managers close stdin.
    command = Path(directory) / f"pidof-{os.getpid()}"
    shutil.copy("/bin/cat", command)
    name = command.name
    with subprocess.Popen([command], stdin=subprocess.PIPE) as first, \
            subprocess.Popen([command], stdin=subprocess.PIPE) as second:
        high, low = map(str, sorted([first.pid, second.pid], reverse=True))
        assert pidof("-s", name) == high + "\n"
        assert pidof("-s", "-o", high, name) == low + "\n"
        assert pidof("-o", low, "-s", name) == high + "\n"
        assert pidof("-o", f"{high},{low}", name, code=1) == ""
        assert pidof("-o", high, "-o", low, name, code=1) == ""
        assert pidof("-o", f"{high},bad", name, code=1) == ""
