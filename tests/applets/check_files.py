"""Exercise file and process applets in a disposable working directory."""

import io
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile
import uuid


binary = Path(sys.argv[1]).resolve()


def run(*args, data=b"", status=0):
    result = subprocess.run([binary, *args], input=data, capture_output=True, timeout=10)
    assert result.returncode == status, (args, result)
    return result.stdout


with tempfile.TemporaryDirectory() as work:
    os.chdir(work)

    Path("input").write_bytes(b"abcd")
    for applet in ("dir", "vdir"):
        assert run(applet, "-1", ".") == b"input\n"
    run("ln", "input", "second")
    assert Path("input").samefile("second")
    Path("alias").symlink_to("input")
    assert run("readlink", "-f", "alias") == os.fsencode(Path("input").resolve()) + b"\n"
