"""Exercise the native interfaces as the unprivileged CI user."""
import os
import pwd
import re
import subprocess
import sys


def run(*args, status=0, **kwargs):
    p = subprocess.run([sys.argv[1], *args], capture_output=True, timeout=5, **kwargs)
    assert p.returncode == status, (args, p.returncode, p.stderr)
    return p.stdout.decode().rstrip("\n")


assert run("id", "-u") == str(os.geteuid())
assert run("id", "-g") == str(os.getegid())
assert run("whoami") == run("id", "-un") == pwd.getpwuid(os.geteuid()).pw_name
assert re.fullmatch("[0-9a-f]{8}", run("hostid"))
try:
    login = os.getlogin()
except OSError:
    run("logname", status=1)
else:
    assert run("logname") == login

from pathlib import Path
import stat
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    f = Path(tmp, "input")
    f.touch()
    run("chmod", "640", f)
    assert stat.S_IMODE(f.stat().st_mode) == 0o640
    run("chmod", "888", f, status=1)
    run("chown", str(os.getuid()), f)
    run("chgrp", str(os.getgid()), f)
    run("mkfifo", Path(tmp, "fifo"))
    run("mknod", Path(tmp, "pipe"), "p")
    assert all(Path(tmp, n).is_fifo() for n in ("fifo", "pipe"))

import grp
assert grp.getgrgid(os.getegid()).gr_name in run("groups").split()
assert int(run("df", ".").splitlines()[1].split()[0]) > 0
with tempfile.NamedTemporaryFile() as f:
    run("sync", f.name)
run("sync", "absent-file", status=1)
