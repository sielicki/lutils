# SPDX-License-Identifier: Apache-2.0
"""Exercise contention, inherited descriptor lifetime and child lock scope."""
import fcntl
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, code=0, pass_fds=()):
    p = subprocess.run([sys.argv[1], "flock", *args], capture_output=True,
                       pass_fds=pass_fds, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (code, b"", b""), p


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "lock"
    with path.open("w") as f:
        fd = f.fileno()
        run("-x", str(fd), pass_fds=(fd,))
        run("-n", path, "/bin/sh", "-c", "exit 7", code=1)
        run("-u", str(fd), pass_fds=(fd,))
        run("-n", path, "/bin/sh", "-c", "exit 7", code=7)
        fcntl.flock(f, fcntl.LOCK_SH)
        run("-sn", path, "/bin/sh", "-c", "exit 0")
        run("-xn", path, "/bin/sh", "-c", "exit 0", code=1)

    probe = """
import fcntl, sys
with open(sys.argv[1]) as f:
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)
sys.exit(1)
"""
    run(path, sys.executable, "-c", probe, path)
