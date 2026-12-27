# SPDX-License-Identifier: Apache-2.0
"""Compare chown failure handling on private, disposable operands."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(command, *args):
    with tempfile.TemporaryDirectory() as work:
        file = Path(work, "input")
        file.write_bytes(b"data")
        Path(work, "dangling").symlink_to("absent")
        result = subprocess.run([*command, *args], cwd=work, capture_output=True, timeout=5,
                                env={**os.environ, "LC_ALL": "C"})
        info = file.stat()
        return result.returncode, result.stdout, result.stderr, info.st_uid, info.st_gid, file.read_bytes()


def compare(*args):
    expected = run(["chown"], *args)
    actual = run([sys.argv[1], "chown"], *args)
    assert actual == expected, (args, expected, actual)


uid = os.geteuid()
if uid != 0:
    # Unprivileged users cannot transfer ownership to a different UID.
    compare(str(uid + 1), "input", "missing")
compare("--", str(uid), "missing", "input", "dangling", "-absent")
compare(str(uid), "missing", "input")
compare("no-such-user-lutils", "input", "missing")
compare(f"{uid}:no-such-group-lutils", "input", "missing")
